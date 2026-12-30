#include "ldtk/ldtk_convert.h"

#include "data/yaml.h"

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <functional>
#include <set>

namespace fried_ldtk
{
    namespace
    {
        using Value = fried_import::Value;
        using Kind = Value::Kind;

        const int s_sceneVersion = 3;
        const int s_maxTiles = 16383;
        const size_t s_manyMaps = 8;
        const int s_flipX = 0x4000;
        const int s_flipY = 0x8000;
        const char *s_textureRoot = "game";

        struct Failure
        {
            std::string m_message;
        };

        Value makeString(const std::string &text)
        {
            Value value;
            value.m_kind = Kind::String;
            value.m_string = text;
            return value;
        }

        Value makeNumber(double number)
        {
            Value value;
            value.m_kind = Kind::Number;
            value.m_number = number;
            value.m_isInteger = number == std::floor(number);
            return value;
        }

        Value makeObject()
        {
            Value value;
            value.m_kind = Kind::Object;
            return value;
        }

        Value makeArray()
        {
            Value value;
            value.m_kind = Kind::Array;
            return value;
        }

        const Value &need(const Value &object, const char *key, Kind kind, const std::string &where)
        {
            const Value *found = object.find(key);
            if (found == nullptr || found->m_kind != kind)
            {
                const char *what = kind == Kind::Number ? "a number" : kind == Kind::String ? "text" : kind == Kind::Array ? "a list" : kind == Kind::Bool ? "true or false" : "a map";
                throw Failure{(where.empty() ? std::string() : where + ": ") + "\"" + key + "\" is missing or is not " + what};
            }
            return *found;
        }

        std::string textOf(const Value &object, const char *key, const std::string &where)
        {
            return need(object, key, Kind::String, where).m_string;
        }

        int intOf(const Value &object, const char *key, const std::string &where)
        {
            return (int)need(object, key, Kind::Number, where).m_number;
        }

        const std::vector<Value> &listOf(const Value &object, const char *key, const std::string &where)
        {
            return need(object, key, Kind::Array, where).m_array;
        }

        std::pair<int, int> pairOf(const Value &object, const char *key, const std::string &where)
        {
            const std::vector<Value> &list = listOf(object, key, where);
            if (list.size() != 2 || list[0].m_kind != Kind::Number || list[1].m_kind != Kind::Number)
            {
                throw Failure{where + ": \"" + key + "\" is not a pair of numbers"};
            }
            return {(int)list[0].m_number, (int)list[1].m_number};
        }

        double numberOr(const Value &object, const char *key, double fallback)
        {
            const Value *found = object.find(key);
            return found != nullptr && found->m_kind == Kind::Number ? found->m_number : fallback;
        }

        std::string stringOr(const Value &object, const char *key)
        {
            const Value *found = object.find(key);
            return found != nullptr && found->m_kind == Kind::String ? found->m_string : std::string();
        }

        std::string joined(const std::vector<std::string> &names)
        {
            std::string text;
            for (const std::string &name : names)
            {
                text += (text.empty() ? "" : ", ") + name;
            }
            return text;
        }

        int floorDivide(int value, int divisor)
        {
            return value >= 0 ? value / divisor : -((-value + divisor - 1) / divisor);
        }

        std::string directoryOf(const std::string &path)
        {
            size_t slash = path.rfind('/');
            return slash == std::string::npos ? std::string() : path.substr(0, slash);
        }

        // The path from the asset root of a path relative to a folder of it, or false when it leads outside.
        bool resolvePath(const std::string &directory, std::string relative, std::string *resolved)
        {
            std::replace(relative.begin(), relative.end(), '\\', '/');
            if (relative.empty() || relative[0] == '/' || (relative.size() > 1 && relative[1] == ':'))
            {
                return false;
            }
            std::vector<std::string> parts;
            std::string all = directory.empty() ? relative : directory + "/" + relative;
            for (size_t start = 0; start <= all.size();)
            {
                size_t end = std::min(all.find('/', start), all.size());
                std::string part = all.substr(start, end - start);
                start = end + 1;
                if (part == "..")
                {
                    if (parts.empty())
                    {
                        return false;
                    }
                    parts.pop_back();
                }
                else if (!part.empty() && part != ".")
                {
                    parts.push_back(part);
                }
            }
            resolved->clear();
            for (const std::string &part : parts)
            {
                *resolved += (resolved->empty() ? "" : "/") + part;
            }
            return true;
        }

        Value assetReference(const std::string &path)
        {
            Value reference = makeObject();
            reference.m_object["root"] = makeString(s_textureRoot);
            reference.m_object["path"] = makeString(path);
            return reference;
        }

        // Warnings with the same cause are reported once, with how often it happened.
        class Warnings
        {
        public:
            void add(const std::string &cause, const std::string &where, const std::string &message)
            {
                addCounted(cause, where, [message](int) { return message; }, 1, false);
            }

            void addCounted(const std::string &cause, const std::string &where, std::function<std::string(int)> message, int count, bool isCounted = true)
            {
                auto found = m_indices.find(cause);
                if (found == m_indices.end())
                {
                    m_indices[cause] = m_groups.size();
                    m_groups.push_back({where, std::move(message), count, 1, isCounted});
                    return;
                }
                m_groups[found->second].m_count += count;
                ++m_groups[found->second].m_places;
            }

            void writeTo(std::vector<std::string> *lines) const
            {
                for (const Group &group : m_groups)
                {
                    std::string line = (group.m_where.empty() ? std::string() : group.m_where + ": ") + group.m_message(group.m_count);
                    if (group.m_places > 1)
                    {
                        line += group.m_isCounted ? " (counted over " + std::to_string(group.m_places) + " layers, the first of which is this one)"
                                                  : " (and " + std::to_string(group.m_places - 1) + " more like it)";
                    }
                    lines->push_back(line);
                }
            }

        private:
            struct Group
            {
                std::string m_where;
                std::function<std::string(int)> m_message;
                int m_count;
                int m_places;
                bool m_isCounted;
            };
            std::vector<Group> m_groups;
            std::map<std::string, size_t> m_indices;
        };

        std::string tiles(int count, const char *one, const char *many)
        {
            return std::to_string(count) + (count == 1 ? " tile " : " tiles ") + (count == 1 ? one : many);
        }

        struct Tileset
        {
            std::string m_name;
            std::string m_relPath;
            bool m_isEmbedded;
            int m_size;
            int m_spacing;
            int m_padding;
            int m_columns;
            int m_rows;
        };

        struct Solid
        {
            std::set<int> m_values;
            int m_collisionLayer = 1;
        };

        struct EntityRule
        {
            std::string m_component;
            std::string m_prefab;
        };

        struct Sidecar
        {
            std::map<std::string, Solid> m_solids;
            std::map<std::string, EntityRule> m_entities;
        };

        // One Tilemap of a layer: tiles that share their offset from the grid and do not cover one another.
        struct Map
        {
            int m_offsetX;
            int m_offsetY;
            std::map<std::pair<int, int>, int> m_cells;
        };

        struct LayerContent
        {
            const Value *m_layer;
            std::vector<Map> m_maps;
            const Tileset *m_tileset = nullptr;
            std::string m_picture;
        };

        struct Prefab
        {
            bool m_isUsable = false;
            std::string m_problem;
            bool m_needsTransformType = false;
            std::set<std::string> m_components;
        };

        class Converter
        {
        public:
            Converter(const std::string &path, const Files &files, std::map<std::string, std::string> *levelOwners, Result *result)
                : m_path(path), m_files(files), m_levelOwners(levelOwners), m_result(result)
            {
            }

            void run(const std::string &text)
            {
                Value project;
                std::string error;
                if (!fried_import::parseYaml(text, &project, &error))
                {
                    throw Failure{error};
                }
                checkVersion(project);
                const Value &definitions = need(project, "defs", Kind::Object, "");
                readTilesets(definitions);
                readSidecar(definitions);

                std::vector<const Value *> levels;
                for (const Value &level : listOf(project, "levels", ""))
                {
                    levels.push_back(&level);
                }
                if (const Value *worlds = project.find("worlds"))
                {
                    for (const Value &world : worlds->m_array)
                    {
                        for (const Value &level : listOf(world, "levels", "a world"))
                        {
                            levels.push_back(&level);
                        }
                    }
                }
                for (const Value *level : levels)
                {
                    try
                    {
                        convertLevel(*level);
                    }
                    catch (const Failure &failure)
                    {
                        m_result->m_errors.push_back(failure.m_message);
                    }
                }
                m_warnings.writeTo(&m_result->m_warnings);
            }

        private:
            const std::string &m_path;
            const Files &m_files;
            std::map<std::string, std::string> *m_levelOwners;
            Result *m_result;
            Warnings m_warnings;
            std::map<int, Tileset> m_tilesets;
            std::map<std::string, Prefab> m_prefabs;
            Sidecar m_sidecar;

            void checkVersion(const Value &project)
            {
                const Value *version = project.find("jsonVersion");
                if (version == nullptr || version->m_kind != Kind::String)
                {
                    throw Failure{"this is not an LDtk project: it has no \"jsonVersion\""};
                }
                const std::string &text = version->m_string;
                size_t dot = text.find('.');
                int major = std::atoi(text.c_str());
                int minor = dot == std::string::npos ? 0 : std::atoi(text.c_str() + dot + 1);
                if (major != 1 || minor < 5)
                {
                    throw Failure{"LDtk JSON version " + text + " is not supported: this converter reads version 1.5, and later 1.x versions with a warning"};
                }
                if (minor > 5)
                {
                    m_warnings.add("version", "", "LDtk JSON version " + text + " is newer than 1.5, which this converter was written for");
                }
            }

            void readTilesets(const Value &definitions)
            {
                for (const Value &entry : listOf(definitions, "tilesets", "defs"))
                {
                    Tileset tileset;
                    tileset.m_name = textOf(entry, "identifier", "defs.tilesets");
                    std::string where = "the tileset " + tileset.m_name;
                    tileset.m_relPath = stringOr(entry, "relPath");
                    tileset.m_isEmbedded = !stringOr(entry, "embedAtlas").empty();
                    tileset.m_size = intOf(entry, "tileGridSize", where);
                    tileset.m_spacing = intOf(entry, "spacing", where);
                    tileset.m_padding = intOf(entry, "padding", where);
                    int step = tileset.m_size + tileset.m_spacing;
                    if (tileset.m_size <= 0 || tileset.m_spacing < 0 || tileset.m_padding < 0)
                    {
                        throw Failure{where + " has a tile size, spacing or padding that no picture can have"};
                    }
                    // The same count Tilemap makes from the picture's width, which the cell numbers follow.
                    tileset.m_columns = std::max(1, (int)(numberOr(entry, "pxWid", 0) - 2 * tileset.m_padding + tileset.m_spacing) / step);
                    tileset.m_rows = std::max(0, (int)(numberOr(entry, "pxHei", 0) - 2 * tileset.m_padding + tileset.m_spacing) / step);
                    m_tilesets[intOf(entry, "uid", where)] = tileset;
                }
            }

            void readSidecar(const Value &definitions)
            {
                std::string path = m_path + ".import";
                std::string text;
                if (!m_files.exists(path))
                {
                    return;
                }
                if (!m_files.read(path, &text))
                {
                    throw Failure{"cannot read " + path};
                }
                Value root;
                std::string error;
                if (!fried_import::parseYaml(text, &root, &error))
                {
                    throw Failure{path + ":" + error};
                }
                if (root.m_kind == Kind::Null)
                {
                    return;
                }
                if (root.m_kind != Kind::Object)
                {
                    throw Failure{path + ": the file is not a map"};
                }
                checkKeys(root, {"solid", "entities"}, path);
                if (const Value *solid = root.find("solid"))
                {
                    readSolids(*solid, definitions, path + ": solid");
                }
                if (const Value *entities = root.find("entities"))
                {
                    readEntityRules(*entities, definitions, path + ": entities");
                }
            }

            static void checkKeys(const Value &map, const std::vector<std::string> &valid, const std::string &where)
            {
                if (map.m_kind != Kind::Object)
                {
                    throw Failure{where + " is not a map"};
                }
                for (const auto &pair : map.m_object)
                {
                    if (std::find(valid.begin(), valid.end(), pair.first) == valid.end())
                    {
                        throw Failure{where + ": unknown key \"" + pair.first + "\": the keys are " + joined(valid)};
                    }
                }
            }

            void readSolids(const Value &solids, const Value &definitions, const std::string &where)
            {
                std::map<std::string, const Value *> layers;
                std::vector<std::string> names;
                for (const Value &layer : listOf(definitions, "layers", "defs"))
                {
                    if (textOf(layer, "__type", "defs.layers") == "IntGrid")
                    {
                        names.push_back(textOf(layer, "identifier", "defs.layers"));
                        layers[names.back()] = &layer;
                    }
                }
                if (solids.m_kind != Kind::Object)
                {
                    throw Failure{where + " is not a map"};
                }
                for (const auto &[name, entry] : solids.m_object)
                {
                    auto layer = layers.find(name);
                    if (layer == layers.end())
                    {
                        throw Failure{where + ": \"" + name + "\" is not an IntGrid layer of the project" + (names.empty() ? ", which has none" : ": they are " + joined(names))};
                    }
                    std::string here = where + ": " + name;
                    checkKeys(entry, {"values", "collisionLayer"}, here);
                    Solid solid;
                    for (const Value &wanted : listOf(entry, "values", here))
                    {
                        solid.m_values.insert(intGridValue(*layer->second, wanted, here));
                    }
                    if (entry.find("collisionLayer"))
                    {
                        solid.m_collisionLayer = intOf(entry, "collisionLayer", here);
                    }
                    m_sidecar.m_solids[name] = solid;
                }
            }

            static int intGridValue(const Value &layer, const Value &wanted, const std::string &where)
            {
                std::vector<std::string> valid;
                for (const Value &value : listOf(layer, "intGridValues", where))
                {
                    int number = intOf(value, "value", where);
                    std::string name = stringOr(value, "identifier");
                    if ((wanted.m_kind == Kind::Number && wanted.m_number == number) || (wanted.m_kind == Kind::String && !name.empty() && wanted.m_string == name))
                    {
                        return number;
                    }
                    valid.push_back(std::to_string(number) + (name.empty() ? "" : " (" + name + ")"));
                }
                std::string asked = wanted.m_kind == Kind::String ? "\"" + wanted.m_string + "\"" : fried_import::toJson(wanted);
                throw Failure{where + " has no value " + asked + ": its values are " + joined(valid)};
            }

            void readEntityRules(const Value &rules, const Value &definitions, const std::string &where)
            {
                std::vector<std::string> names;
                for (const Value &entity : listOf(definitions, "entities", "defs"))
                {
                    names.push_back(textOf(entity, "identifier", "defs.entities"));
                }
                if (rules.m_kind != Kind::Object)
                {
                    throw Failure{where + " is not a map"};
                }
                for (const auto &[name, entry] : rules.m_object)
                {
                    if (std::find(names.begin(), names.end(), name) == names.end())
                    {
                        throw Failure{where + ": \"" + name + "\" is not an entity of the project" + (names.empty() ? ", which has none" : ": they are " + joined(names))};
                    }
                    checkKeys(entry, {"component", "prefab"}, where + ": " + name);
                    EntityRule rule;
                    for (const auto &[key, value] : entry.m_object)
                    {
                        if (value.m_kind != Kind::String || value.m_string.empty())
                        {
                            throw Failure{where + ": " + name + ": \"" + key + "\" must be a name"};
                        }
                        (key == "component" ? rule.m_component : rule.m_prefab) = value.m_string;
                    }
                    m_sidecar.m_entities[name] = rule;
                }
            }

            void takeName(const std::string &name)
            {
                if (name.empty() || name == "." || name == ".." || name.find_first_of("/\\:") != std::string::npos)
                {
                    throw Failure{"the level name \"" + name + "\" cannot be the name of a file"};
                }
                for (const char *suffix : {".scene.yaml", ".scene.json"})
                {
                    if (m_files.exists("scenes/" + name + suffix))
                    {
                        throw Failure{"the level " + name + " has the same name as the scene file scenes/" + name + suffix};
                    }
                }
                auto owner = m_levelOwners->find(name);
                if (owner != m_levelOwners->end())
                {
                    throw Failure{owner->second == m_path ? "two levels are named " + name : "the level " + name + " has the same name as a level of " + owner->second};
                }
                (*m_levelOwners)[name] = m_path;
            }

            void convertLevel(const Value &level)
            {
                std::string name = textOf(level, "identifier", "a level");
                std::string where = "level " + name;
                takeName(name);

                Value external;
                const Value *layers = level.find("layerInstances");
                if (layers == nullptr || layers->m_kind == Kind::Null)
                {
                    std::string relative = textOf(level, "externalRelPath", where);
                    std::string path, text, error;
                    if (!resolvePath(directoryOf(m_path), relative, &path) || !m_files.read(path, &text))
                    {
                        throw Failure{where + ": cannot read its level file " + relative};
                    }
                    if (!fried_import::parseYaml(text, &external, &error))
                    {
                        throw Failure{where + ": " + path + ":" + error};
                    }
                    layers = external.find("layerInstances");
                }
                if (layers == nullptr || layers->m_kind != Kind::Array)
                {
                    throw Failure{where + ": \"layerInstances\" is missing or is not a list"};
                }

                // LDtk lists the top layer first, and a scene draws its children in order.
                std::vector<LayerContent> contents;
                for (auto layer = layers->m_array.rbegin(); layer != layers->m_array.rend(); ++layer)
                {
                    LayerContent content;
                    content.m_layer = &*layer;
                    readTiles(&content, where);
                    contents.push_back(std::move(content));
                }

                // Entities draw at priority 0, their prefab's own, so the tiles under the topmost layer of entities are below it and the rest above.
                int mapCount = 0;
                int below = -1;
                for (const LayerContent &content : contents)
                {
                    const Value *entities = content.m_layer->find("entityInstances");
                    if (entities != nullptr && !entities->m_array.empty() && isShown(*content.m_layer))
                    {
                        below = mapCount;
                    }
                    mapCount += (int)content.m_maps.size();
                }
                below = below < 0 ? mapCount : below;

                Value children = makeArray();
                int slot = 0;
                for (const LayerContent &content : contents)
                {
                    const Value &layer = *content.m_layer;
                    std::string layerName = textOf(layer, "__identifier", where);
                    std::string here = where + ", layer " + layerName;
                    for (size_t index = 0; index < content.m_maps.size(); ++index, ++slot)
                    {
                        int priority = slot < below ? slot - below : slot - below + 1;
                        children.m_array.push_back(tilemapObject(content, index, priority, layerName, here));
                    }
                    addSolids(layer, layerName, here, &children);
                    addEntities(layer, where, here, &children);
                }

                Value root = makeObject();
                root.m_object["id"] = makeString(textOf(level, "iid", where));
                root.m_object["name"] = makeString(name);
                root.m_object["transform"] = transform(0, 0);
                root.m_object["children"] = std::move(children);

                Value scene = makeObject();
                scene.m_object["version"] = makeNumber(s_sceneVersion);
                scene.m_object["name"] = makeString(name);
                Value objects = makeArray();
                objects.m_array.push_back(std::move(root));
                scene.m_object["objects"] = std::move(objects);
                m_result->m_scenes.push_back({name, std::move(scene)});
            }

            static Value transform(double x, double y)
            {
                Value value = makeObject();
                value.m_object["type"] = makeString("Transform2D");
                value.m_object["x"] = makeNumber(x);
                value.m_object["y"] = makeNumber(y);
                return value;
            }

            static bool isShown(const Value &layer)
            {
                const Value *visible = layer.find("visible");
                return (visible == nullptr || visible->m_kind != Kind::Bool || visible->m_bool) && numberOr(layer, "__opacity", 1) > 0;
            }

            void readTiles(LayerContent *content, const std::string &level)
            {
                const Value &layer = *content->m_layer;
                std::string layerName = textOf(layer, "__identifier", level);
                std::string where = level + ", layer " + layerName;
                std::vector<const Value *> list;
                for (const char *key : {"gridTiles", "autoLayerTiles"})
                {
                    if (const Value *found = layer.find(key))
                    {
                        for (const Value &tile : found->m_array)
                        {
                            list.push_back(&tile);
                        }
                    }
                }
                if (list.empty() || !isShown(layer))
                {
                    return;
                }
                auto warn = [&](const std::string &message) {
                    m_warnings.add("layer " + layerName + ": " + message, where, message);
                };

                const Value *uid = layer.find("__tilesetDefUid");
                auto found = uid != nullptr && uid->m_kind == Kind::Number ? m_tilesets.find((int)uid->m_number) : m_tilesets.end();
                if (found == m_tilesets.end())
                {
                    warn("the layer has no tileset, so it is left out");
                    return;
                }
                const Tileset &tileset = found->second;
                if (tileset.m_isEmbedded)
                {
                    warn("the tileset " + tileset.m_name + " is LDtk's internal icons, which are not a file of the project, so the layer is left out");
                    return;
                }
                if (tileset.m_relPath.empty())
                {
                    warn("the tileset " + tileset.m_name + " has no picture, so the layer is left out");
                    return;
                }
                if (!resolvePath(directoryOf(m_path), tileset.m_relPath, &content->m_picture))
                {
                    warn("the picture " + tileset.m_relPath + " of the tileset " + tileset.m_name + " is outside assets/, so the layer is left out");
                    return;
                }
                if (!m_files.exists(content->m_picture))
                {
                    warn("the picture " + content->m_picture + " of the tileset " + tileset.m_name + " does not exist, so the layer is left out");
                    return;
                }
                if ((long long)tileset.m_columns * tileset.m_rows > s_maxTiles)
                {
                    throw Failure{where + ": the tileset " + tileset.m_name + " has " + std::to_string((long long)tileset.m_columns * tileset.m_rows) +
                                  " tiles, and a Tilemap has at most " + std::to_string(s_maxTiles)};
                }
                content->m_tileset = &tileset;

                double opacity = numberOr(layer, "__opacity", 1);
                if (opacity < 1)
                {
                    warn("opacity is not supported, so the layer is drawn opaque");
                }

                int broken = 0;
                int translucent = 0;
                // The tiles placed so far by the grid cell of their top left corner, with the map each is in.
                std::map<std::pair<int, int>, std::vector<std::pair<std::pair<int, int>, int>>> placed;
                for (const Value *tile : list)
                {
                    double alpha = numberOr(*tile, "a", 1);
                    if (alpha <= 0)
                    {
                        continue;
                    }
                    std::pair<int, int> at = pairOf(*tile, "px", where);
                    std::pair<int, int> source = pairOf(*tile, "src", where);
                    int step = tileset.m_size + tileset.m_spacing;
                    int fromX = source.first - tileset.m_padding;
                    int fromY = source.second - tileset.m_padding;
                    if (fromX < 0 || fromY < 0 || fromX % step != 0 || fromY % step != 0 || fromX / step >= tileset.m_columns || fromY / step >= tileset.m_rows)
                    {
                        ++broken;
                        continue;
                    }
                    int value = fromY / step * tileset.m_columns + fromX / step + 1;
                    int flips = intOf(*tile, "f", where);
                    value |= (flips & 1 ? s_flipX : 0) | (flips & 2 ? s_flipY : 0);
                    if (alpha < 1)
                    {
                        ++translucent;
                    }

                    // A Tilemap's cells are the size of its tiles, whatever the grid of the layer is.
                    int column = floorDivide(at.first, tileset.m_size);
                    int row = floorDivide(at.second, tileset.m_size);
                    int offsetX = at.first - column * tileset.m_size;
                    int offsetY = at.second - row * tileset.m_size;
                    int lowest = 0;
                    for (int y = row - 1; y <= row + 1; ++y)
                    {
                        for (int x = column - 1; x <= column + 1; ++x)
                        {
                            auto near = placed.find({x, y});
                            if (near == placed.end())
                            {
                                continue;
                            }
                            for (const auto &[other, map] : near->second)
                            {
                                if (std::abs(other.first - at.first) < tileset.m_size && std::abs(other.second - at.second) < tileset.m_size)
                                {
                                    lowest = std::max(lowest, map + 1);
                                }
                            }
                        }
                    }
                    size_t map = (size_t)lowest;
                    while (map < content->m_maps.size() && (content->m_maps[map].m_offsetX != offsetX || content->m_maps[map].m_offsetY != offsetY))
                    {
                        ++map;
                    }
                    if (map == content->m_maps.size())
                    {
                        content->m_maps.push_back({offsetX, offsetY, {}});
                    }
                    content->m_maps[map].m_cells[{column, row}] = value;
                    placed[{column, row}].push_back({at, (int)map});
                }
                if (tileset.m_size > intOf(layer, "__gridSize", where) && content->m_maps.size() > s_manyMaps)
                {
                    warn("tiles of " + tileset.m_name + " larger than the grid overlap one another in a chain, which takes " + std::to_string(content->m_maps.size()) +
                             " Tilemaps to draw in order");
                }
                if (broken > 0)
                {
                    m_warnings.addCounted("broken " + layerName, where,
                                   [name = tileset.m_name](int count) { return tiles(count, "is", "are") + " not a whole tile of the picture of " + name + ", so left out"; }, broken);
                }
                if (translucent > 0)
                {
                    m_warnings.addCounted("translucent " + layerName, where,
                                   [](int count) { return tiles(count, "has", "have") + " partial opacity, which is not supported, so drawn opaque"; }, translucent);
                }
            }

            Value tilemapObject(const LayerContent &content, size_t index, int priority, const std::string &layerName, const std::string &where)
            {
                const Value &layer = *content.m_layer;
                const Map &map = content.m_maps[index];
                const Tileset &tileset = *content.m_tileset;
                int left = 0;
                int top = 0;
                int grid = intOf(layer, "__gridSize", where);
                int right = (intOf(layer, "__cWid", where) * grid + tileset.m_size - 1) / tileset.m_size;
                int bottom = (intOf(layer, "__cHei", where) * grid + tileset.m_size - 1) / tileset.m_size;
                for (const auto &[cell, value] : map.m_cells)
                {
                    left = std::min(left, cell.first);
                    top = std::min(top, cell.second);
                    right = std::max(right, cell.first + 1);
                    bottom = std::max(bottom, cell.second + 1);
                }

                std::string cells;
                for (int row = top; row < bottom; ++row)
                {
                    cells += row == top ? "" : "\n";
                    for (int column = left; column < right; ++column)
                    {
                        auto cell = map.m_cells.find({column, row});
                        cells += column == left ? "" : " ";
                        cells += std::to_string(cell == map.m_cells.end() ? 0 : cell->second);
                    }
                }

                Value component = makeObject();
                component.m_object["type"] = makeString("Tilemap");
                component.m_object["texture"] = assetReference(content.m_picture);
                component.m_object["tileWidth"] = makeNumber(tileset.m_size);
                component.m_object["tileHeight"] = makeNumber(tileset.m_size);
                component.m_object["spacing"] = makeNumber(tileset.m_spacing);
                component.m_object["margin"] = makeNumber(tileset.m_padding);
                component.m_object["mapWidth"] = makeNumber(right - left);
                component.m_object["mapHeight"] = makeNumber(bottom - top);
                component.m_object["priority"] = makeNumber(priority);
                component.m_object["cells"] = makeString(cells);

                std::string number = std::to_string(index + 1);
                return object(textOf(layer, "iid", where) + "-" + number, index == 0 ? layerName : layerName + " " + number,
                              transform(intOf(layer, "__pxTotalOffsetX", where) + map.m_offsetX + left * tileset.m_size,
                                        intOf(layer, "__pxTotalOffsetY", where) + map.m_offsetY + top * tileset.m_size),
                              std::move(component));
            }

            static Value object(const std::string &id, const std::string &name, Value place, Value component)
            {
                Value result = makeObject();
                result.m_object["id"] = makeString(id);
                result.m_object["name"] = makeString(name);
                result.m_object["transform"] = std::move(place);
                Value components = makeArray();
                components.m_array.push_back(std::move(component));
                result.m_object["components"] = std::move(components);
                return result;
            }

            void addSolids(const Value &layer, const std::string &layerName, const std::string &where, Value *children)
            {
                auto solid = m_sidecar.m_solids.find(layerName);
                if (solid == m_sidecar.m_solids.end())
                {
                    return;
                }
                int width = intOf(layer, "__cWid", where);
                int height = intOf(layer, "__cHei", where);
                int grid = intOf(layer, "__gridSize", where);
                const std::vector<Value> &values = listOf(layer, "intGridCsv", where);
                if (width <= 0 || height <= 0 || values.size() != (size_t)width * (size_t)height)
                {
                    throw Failure{where + ": \"intGridCsv\" does not have a value for each cell of the layer"};
                }
                std::vector<char> open(values.size(), 0);
                for (size_t i = 0; i < values.size(); ++i)
                {
                    open[i] = solid->second.m_values.count((int)values[i].m_number) > 0;
                }

                int count = 0;
                std::string iid = textOf(layer, "iid", where);
                for (int row = 0; row < height; ++row)
                {
                    for (int column = 0; column < width; ++column)
                    {
                        if (!open[row * width + column])
                        {
                            continue;
                        }
                        int runEnd = column + 1;
                        while (runEnd < width && open[row * width + runEnd])
                        {
                            ++runEnd;
                        }
                        int rowEnd = row + 1;
                        while (rowEnd < height && std::all_of(open.begin() + rowEnd * width + column, open.begin() + rowEnd * width + runEnd, [](char c) { return c != 0; }))
                        {
                            ++rowEnd;
                        }
                        for (int at = row; at < rowEnd; ++at)
                        {
                            std::fill(open.begin() + at * width + column, open.begin() + at * width + runEnd, 0);
                        }

                        Value collider = makeObject();
                        collider.m_object["type"] = makeString("Collider2D");
                        collider.m_object["width"] = makeNumber((runEnd - column) * grid);
                        collider.m_object["height"] = makeNumber((rowEnd - row) * grid);
                        collider.m_object["collisionLayer"] = makeNumber(solid->second.m_collisionLayer);
                        std::string number = std::to_string(++count);
                        children->m_array.push_back(object(iid + "-solid-" + number, layerName + " solid " + number,
                                                           transform(intOf(layer, "__pxTotalOffsetX", where) + column * grid,
                                                                     intOf(layer, "__pxTotalOffsetY", where) + row * grid),
                                                           std::move(collider)));
                    }
                }
            }

            const Prefab &prefab(const std::string &name, const std::string &where)
            {
                auto known = m_prefabs.find(name);
                if (known != m_prefabs.end())
                {
                    return known->second;
                }
                Prefab found;
                std::string path;
                for (const char *suffix : {".scene.yaml", ".scene.json"})
                {
                    if (m_files.exists("scenes/" + name + suffix))
                    {
                        path = "scenes/" + name + suffix;
                        break;
                    }
                }
                if (path.empty())
                {
                    found.m_problem = "there is no scene file scenes/" + name + ".scene.yaml or scenes/" + name + ".scene.json to instance";
                }
                else
                {
                    std::string text, error;
                    Value scene;
                    if (!m_files.read(path, &text))
                    {
                        throw Failure{where + ": cannot read " + path};
                    }
                    if (!fried_import::parseYaml(text, &scene, &error))
                    {
                        throw Failure{where + ": " + path + ":" + error};
                    }
                    readPrefab(scene, name, &found);
                }
                return m_prefabs[name] = found;
            }

            static void readPrefab(const Value &scene, const std::string &name, Prefab *found)
            {
                const Value *objects = scene.find("objects");
                if (objects == nullptr || objects->m_kind != Kind::Array || objects->m_array.size() != 1)
                {
                    found->m_problem = "the scene " + name + " does not have exactly one root object";
                    return;
                }
                const Value &root = objects->m_array[0];
                if (root.find("instance"))
                {
                    found->m_problem = "the root of the scene " + name + " is itself an instance, which cannot be instanced";
                    return;
                }
                const Value *place = root.find("transform");
                std::string type = place == nullptr ? std::string() : stringOr(*place, "type");
                if (type == "Transform3D" || type == "RectTransform")
                {
                    found->m_problem = "the root of the scene " + name + " has a " + type + ", which an entity cannot place";
                    return;
                }
                found->m_needsTransformType = type.empty() || type == "Transform";
                if (const Value *components = root.find("components"))
                {
                    for (const Value &component : components->m_array)
                    {
                        found->m_components.insert(stringOr(component, "type"));
                    }
                }
                found->m_isUsable = true;
            }

            void addEntities(const Value &layer, const std::string &level, const std::string &layerWhere, Value *children)
            {
                const Value *entities = layer.find("entityInstances");
                if (entities == nullptr || !isShown(layer))
                {
                    return;
                }
                if (numberOr(layer, "__opacity", 1) < 1 && !entities->m_array.empty())
                {
                    std::string layerName = textOf(layer, "__identifier", layerWhere);
                    m_warnings.add("layer " + layerName + ": entity opacity", layerWhere, "opacity is not supported, so the entities are drawn opaque");
                }
                for (const Value &entity : entities->m_array)
                {
                    std::string name = textOf(entity, "__identifier", layerWhere);
                    std::string where = level + ", entity " + name;
                    auto rule = m_sidecar.m_entities.find(name);
                    bool hasRule = rule != m_sidecar.m_entities.end();
                    std::string prefabName = hasRule && !rule->second.m_prefab.empty() ? rule->second.m_prefab : name;
                    std::string componentName = hasRule && !rule->second.m_component.empty() ? rule->second.m_component : name;
                    const Prefab &file = prefab(prefabName, where);
                    if (!file.m_isUsable)
                    {
                        m_warnings.add("entity " + name + ": " + file.m_problem, where, file.m_problem + ", so the entity is left out");
                        continue;
                    }

                    std::pair<int, int> at = pairOf(entity, "px", where);
                    const std::vector<Value> &pivot = listOf(entity, "__pivot", where);
                    if (pivot.size() != 2)
                    {
                        throw Failure{where + ": \"__pivot\" is not a pair of numbers"};
                    }
                    Value place = makeObject();
                    if (file.m_needsTransformType)
                    {
                        place.m_object["type"] = makeString("Transform2D");
                    }
                    place.m_object["x"] = makeNumber(intOf(layer, "__pxTotalOffsetX", where) + at.first - pivot[0].m_number * intOf(entity, "width", where));
                    place.m_object["y"] = makeNumber(intOf(layer, "__pxTotalOffsetY", where) + at.second - pivot[1].m_number * intOf(entity, "height", where));

                    Value instance = makeObject();
                    instance.m_object["id"] = makeString(textOf(entity, "iid", where));
                    instance.m_object["instance"] = makeString(prefabName);
                    instance.m_object["transform"] = std::move(place);

                    Value component = makeObject();
                    for (const Value &field : listOf(entity, "fieldInstances", where))
                    {
                        addField(field, name, where, &component);
                    }
                    if (!component.m_object.empty())
                    {
                        if (file.m_components.count(componentName) == 0)
                        {
                            std::string message = "the root of the scene " + prefabName + " has no component " + componentName + ", so the fields of the entity are not written";
                            m_warnings.add("entity " + name + ": " + message, where, message);
                        }
                        else
                        {
                            component.m_object["type"] = makeString(componentName);
                            Value components = makeArray();
                            components.m_array.push_back(std::move(component));
                            instance.m_object["components"] = std::move(components);
                        }
                    }
                    children->m_array.push_back(std::move(instance));
                }
            }

            void addField(const Value &field, const std::string &entity, const std::string &where, Value *component)
            {
                std::string name = textOf(field, "__identifier", where);
                std::string type = textOf(field, "__type", where);
                const Value *value = field.find("__value");
                if (value == nullptr || value->m_kind == Kind::Null)
                {
                    return;
                }
                auto leaveOut = [&](const std::string &message) {
                    std::string here = where + ", field " + name;
                    m_warnings.add("entity " + entity + ", field " + name + ": " + message, here, message + ", so the field is left out");
                };
                bool isEnum = type.rfind("LocalEnum.", 0) == 0 || type.rfind("ExternEnum.", 0) == 0;
                Value written = *value;
                if (name == "type")
                {
                    leaveOut("\"type\" is what names the component in a scene file");
                    return;
                }
                if ((type == "Int" || type == "Float") && value->m_kind == Kind::Number)
                {
                    written.m_isInteger = type == "Int";
                }
                else if (type == "Bool" && value->m_kind == Kind::Bool)
                {
                }
                else if ((type == "String" || type == "Multilines" || isEnum) && value->m_kind == Kind::String)
                {
                }
                else if (type == "Color" && value->m_kind == Kind::String && value->m_string.size() == 7 && value->m_string[0] == '#' &&
                         value->m_string.find_first_not_of("0123456789abcdefABCDEF", 1) == std::string::npos)
                {
                    long bits = std::strtol(value->m_string.c_str() + 1, nullptr, 16);
                    written = makeObject();
                    written.m_object["r"] = makeNumber((bits >> 16) & 255);
                    written.m_object["g"] = makeNumber((bits >> 8) & 255);
                    written.m_object["b"] = makeNumber(bits & 255);
                    written.m_object["a"] = makeNumber(255);
                }
                else if (type == "FilePath" && value->m_kind == Kind::String)
                {
                    std::string path;
                    if (!resolvePath(directoryOf(m_path), value->m_string, &path))
                    {
                        leaveOut("the file " + value->m_string + " is outside assets/");
                        return;
                    }
                    written = assetReference(path);
                }
                else
                {
                    leaveOut("fields of the type " + type + " are not supported");
                    return;
                }
                component->m_object[name] = std::move(written);
            }
        };
    }

    bool convert(const std::string &path, const std::string &text, const Files &files, std::map<std::string, std::string> *levelOwners, Result *result)
    {
        Converter converter(path, files, levelOwners, result);
        try
        {
            converter.run(text);
        }
        catch (const Failure &failure)
        {
            result->m_errors.push_back(failure.m_message);
        }
        return result->m_errors.empty();
    }
}
