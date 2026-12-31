#include "navigation_bake.h"

#ifndef FRIED_IMPORT_RECAST

namespace fried_import
{
    bool bakeNavigation(const std::filesystem::path &, const std::filesystem::path &, const std::filesystem::path &, const ModuleFilter &, bool *isDue,
                        std::string *error)
    {
        *isDue = false;
        *error = "navigation3d uses recast, and this fried_import was built without it (FRIED_IMPORT_RECAST)";
        return false;
    }
}

#else

#include "data/yaml.h"
#include "modules/recast/navmesh_bake.h"
#include "modules/recast/navmesh_format.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <fstream>
#include <iostream>
#include <iterator>
#include <sstream>
#include <vector>

namespace fs = std::filesystem;

namespace fried_import
{
    namespace
    {
        constexpr double c_radians = 0.017453292519943295;
        constexpr double c_degrees = 57.29577951308232;

        double numberOf(const Value *data, const char *field, double otherwise)
        {
            const Value *value = data ? data->find(field) : nullptr;
            return value && value->m_kind == Value::Kind::Number ? value->m_number : otherwise;
        }

        bool boolOf(const Value *data, const char *field, bool otherwise)
        {
            const Value *value = data ? data->find(field) : nullptr;
            return value && value->m_kind == Value::Kind::Bool ? value->m_bool : otherwise;
        }

        std::string textOf(const Value *data, const char *field, const char *otherwise = "")
        {
            const Value *value = data ? data->find(field) : nullptr;
            return value && value->m_kind == Value::Kind::String ? value->m_string : otherwise;
        }

        const std::vector<Value> &listOf(const Value &data, const char *field)
        {
            static const std::vector<Value> none;
            const Value *value = data.find(field);
            return value && value->m_kind == Value::Kind::Array ? value->m_array : none;
        }

        const Value *componentOf(const Value &object, const char *type)
        {
            for (const Value &component : listOf(object, "components"))
            {
                if (textOf(&component, "type") == type)
                {
                    return &component;
                }
            }
            return nullptr;
        }

        Value readScene(const fs::path &path, const ModuleFilter &modules)
        {
            std::ifstream stream(path, std::ios::binary);
            std::stringstream text;
            text << stream.rdbuf();
            Value scene;
            std::string error;
            if (!stream || !parseYaml(text.str(), &scene, &error))
            {
                throw path.string() + ":" + (error.empty() ? std::string(" cannot be read") : error);
            }
            std::map<std::string, int> leftOut;
            removeLeftOutComponents(&scene, modules, &leftOut);
            return scene;
        }

        // What SceneLoader.mergeFields does.
        Value merged(const Value *base, const Value &over)
        {
            Value result;
            result.m_kind = Value::Kind::Object;
            if (base)
            {
                result.m_object = base->m_object;
            }
            for (const auto &[field, value] : over.m_object)
            {
                result.m_object[field] = value;
            }
            return result;
        }

        // Puts the file's root, with the entry's fields over it, where an object instances it, as SceneLoader.buildInstance does.
        Value expand(const Value &object, const fs::path &assets, const ModuleFilter &modules, std::vector<std::string> *instancing)
        {
            const std::string name = textOf(&object, "instance");
            Value result = object;
            if (!name.empty())
            {
                if (std::find(instancing->begin(), instancing->end(), name) != instancing->end())
                {
                    throw "the scene " + name + " ends up instancing itself";
                }
                if (object.find("children"))
                {
                    throw "an instance of " + name + " has children, which an instance cannot have";
                }
                fs::path file = assets / "scenes" / (name + ".scene.yaml");
                if (!fs::exists(file))
                {
                    file = assets / "scenes" / (name + ".scene.json");
                }
                // An LDtk level, which has no scene file here and holds nothing solid in 3D.
                if (!fs::exists(file))
                {
                    return object;
                }
                const Value prefab = readScene(file, modules);
                const std::vector<Value> &roots = listOf(prefab, "objects");
                if (roots.size() != 1 || roots[0].find("instance"))
                {
                    throw "the scene " + name + " cannot be instanced, which takes one top-level object that is not an instance";
                }
                result = roots[0];
                for (const auto &[field, value] : object.m_object)
                {
                    if (field == "instance" || field == "id")
                    {
                        continue;
                    }
                    if (field == "transform")
                    {
                        result.m_object[field] = merged(result.find("transform"), value);
                    }
                    else if (field == "components")
                    {
                        Value list;
                        list.m_kind = Value::Kind::Array;
                        list.m_array = listOf(result, "components");
                        for (const Value &change : value.m_array)
                        {
                            auto found = std::find_if(list.m_array.begin(), list.m_array.end(),
                                                      [&](const Value &component) { return textOf(&component, "type") == textOf(&change, "type"); });
                            if (found == list.m_array.end())
                            {
                                list.m_array.push_back(change);
                            }
                            else
                            {
                                *found = merged(&*found, change);
                            }
                        }
                        result.m_object[field] = list;
                    }
                    else
                    {
                        result.m_object[field] = value;
                    }
                }
                instancing->push_back(name);
            }
            auto children = result.m_object.find("children");
            if (children != result.m_object.end())
            {
                for (Value &child : children->second.m_array)
                {
                    child = expand(child, assets, modules, instancing);
                }
            }
            if (!name.empty())
            {
                instancing->pop_back();
            }
            return result;
        }

        // Rotation.toMatrix, row by row.
        void toMatrix(const double *angles, double *out)
        {
            const double sinX = std::sin(angles[0] * c_radians), cosX = std::cos(angles[0] * c_radians);
            const double sinY = std::sin(angles[1] * c_radians), cosY = std::cos(angles[1] * c_radians);
            const double sinZ = std::sin(angles[2] * c_radians), cosZ = std::cos(angles[2] * c_radians);
            out[0] = cosY * cosZ + sinY * sinX * sinZ;
            out[1] = sinY * sinX * cosZ - cosY * sinZ;
            out[2] = sinY * cosX;
            out[3] = cosX * sinZ;
            out[4] = cosX * cosZ;
            out[5] = -sinX;
            out[6] = cosY * sinX * sinZ - sinY * cosZ;
            out[7] = sinY * sinZ + cosY * sinX * cosZ;
            out[8] = cosY * cosX;
        }

        // Rotation.toAngles.
        void toAngles(const double *m, double *out)
        {
            const double sinX = std::max(-1.0, std::min(1.0, -m[5]));
            out[0] = std::asin(sinX) * c_degrees;
            if (std::fabs(sinX) < 0.9999999)
            {
                out[1] = std::atan2(m[2], m[8]) * c_degrees;
                out[2] = std::atan2(m[3], m[4]) * c_degrees;
            }
            else
            {
                out[1] = std::atan2(-m[6], m[0]) * c_degrees;
                out[2] = 0.0;
            }
        }

        struct World
        {
            bool m_is3D = false;
            double m_position[3] = {0, 0, 0};
            double m_angles[3] = {0, 0, 0};
            double m_scale[3] = {1, 1, 1};
        };

        // Transform3D.ensureWorld. A parent that is not a Transform3D counts as none.
        World worldOf(const Value &object, const World &parent)
        {
            const Value *data = object.find("transform");
            World world;
            if (textOf(data, "type") != "Transform3D")
            {
                return world;
            }
            world.m_is3D = true;
            const double position[3] = {numberOf(data, "x", 0), numberOf(data, "y", 0), numberOf(data, "z", 0)};
            const double angles[3] = {numberOf(data, "rotationX", 0), numberOf(data, "rotationY", 0), numberOf(data, "rotationZ", 0)};
            const double scale[3] = {numberOf(data, "scaleX", 1), numberOf(data, "scaleY", 1), numberOf(data, "scaleZ", 1)};
            const bool isTurned = parent.m_angles[0] != 0 || parent.m_angles[1] != 0 || parent.m_angles[2] != 0;
            double parentTurn[9];
            toMatrix(parent.m_angles, parentTurn);
            for (int axis = 0; axis < 3; ++axis)
            {
                world.m_scale[axis] = parent.m_scale[axis] * scale[axis];
                if (!isTurned)
                {
                    world.m_position[axis] = parent.m_position[axis] + position[axis] * parent.m_scale[axis];
                    world.m_angles[axis] = angles[axis];
                }
                else
                {
                    world.m_position[axis] = parent.m_position[axis] + parentTurn[axis * 3] * (position[0] * parent.m_scale[0]) +
                                             parentTurn[axis * 3 + 1] * (position[1] * parent.m_scale[1]) +
                                             parentTurn[axis * 3 + 2] * (position[2] * parent.m_scale[2]);
                }
            }
            if (isTurned)
            {
                double own[9], turned[9];
                toMatrix(angles, own);
                for (int row = 0; row < 3; ++row)
                {
                    for (int column = 0; column < 3; ++column)
                    {
                        turned[row * 3 + column] = parentTurn[row * 3] * own[column] + parentTurn[row * 3 + 1] * own[3 + column] +
                                                   parentTurn[row * 3 + 2] * own[6 + column];
                    }
                }
                toAngles(turned, world.m_angles);
            }
            return world;
        }

        struct Body
        {
            bool m_isStatic = false;
            World m_world;
            // The object whose first collider is the body's shape: its own, or the first child that has one.
            const Value *m_holder = nullptr;
        };

        struct Scene
        {
            bool m_isJolt = false;
            unsigned int m_mask = 1;
            std::vector<fried_navmesh::Primitive> m_primitives;
        };

        fried_navmesh::Primitive primitiveOf(const Value &collider, const World &world, const Body *body, bool isJolt)
        {
            fried_navmesh::Primitive primitive;
            const char *sizes[] = {"sizeX", "sizeY", "sizeZ"};
            const char *centers[] = {"centerX", "centerY", "centerZ"};
            double center[3];
            for (int axis = 0; axis < 3; ++axis)
            {
                primitive.m_size[axis] = std::fabs(numberOf(&collider, sizes[axis], 1) * world.m_scale[axis]);
                center[axis] = numberOf(&collider, centers[axis], 0) * world.m_scale[axis];
            }
            double turn[9] = {1, 0, 0, 0, 1, 0, 0, 0, 1};
            // The kinematic backend ignores turns and takes every shape for its box.
            if (isJolt)
            {
                const std::string shape = textOf(&collider, "shape", "Box");
                primitive.m_shape = shape == "Sphere" ? 1 : shape == "Capsule" ? 2 : shape == "Cylinder" ? 3 : 0;
                toMatrix(body ? body->m_world.m_angles : world.m_angles, turn);
            }
            for (int row = 0; row < 3; ++row)
            {
                for (int column = 0; column < 3; ++column)
                {
                    primitive.m_matrix[row * 4 + column] = turn[row * 3 + column];
                }
                primitive.m_matrix[row * 4 + 3] = world.m_position[row] + turn[row * 3] * center[0] + turn[row * 3 + 1] * center[1] + turn[row * 3 + 2] * center[2];
            }
            return primitive;
        }

        void gather(const Value &object, const World &parent, bool isParentActive, const Body *inherited, Scene *scene)
        {
            const World world = worldOf(object, parent);
            const bool isActive = isParentActive && boolOf(&object, "active", true);
            Body own;
            const Body *body = inherited;
            if (const Value *data = componentOf(object, "Body3D"))
            {
                own.m_isStatic = textOf(data, "bodyType", "Kinematic") == "Static";
                own.m_world = world;
                own.m_holder = componentOf(object, "Collider3D") ? &object : nullptr;
                for (const Value &child : listOf(object, "children"))
                {
                    if (!own.m_holder && componentOf(child, "Collider3D"))
                    {
                        own.m_holder = &child;
                    }
                }
                body = &own;
            }

            const Value *first = componentOf(object, "Collider3D");
            for (const Value &component : listOf(object, "components"))
            {
                if (textOf(&component, "type") != "Collider3D" || !world.m_is3D || !isActive || (body && !body->m_isStatic))
                {
                    continue;
                }
                const bool isShapeOfBody = body && body->m_holder == &object && &component == first;
                // Jolt gives a collider under a body that is not the body's shape no body of its own.
                if (scene->m_isJolt && body && !isShapeOfBody)
                {
                    continue;
                }
                const unsigned int layer = (unsigned int)(long long)numberOf(&component, "collisionLayer", 1);
                if (!boolOf(&component, "enabled", true) || boolOf(&component, "isTrigger", false) || !(layer & scene->m_mask) ||
                    world.m_scale[0] == 0 || world.m_scale[1] == 0 || world.m_scale[2] == 0)
                {
                    continue;
                }
                scene->m_primitives.push_back(primitiveOf(component, world, isShapeOfBody ? body : nullptr, scene->m_isJolt));
            }
            for (const Value &child : listOf(object, "children"))
            {
                gather(child, world, isActive, body, scene);
            }
        }

        const Value *findMesh(const Value &object, int *count)
        {
            const Value *found = componentOf(object, "NavigationMesh3D");
            *count += found ? 1 : 0;
            for (const Value &child : listOf(object, "children"))
            {
                const Value *inside = findMesh(child, count);
                found = found ? found : inside;
            }
            return found;
        }

        bool isBakedFrom(const fs::path &path, uint64_t hash)
        {
            std::ifstream stream(path, std::ios::binary);
            const std::vector<char> bytes((std::istreambuf_iterator<char>(stream)), std::istreambuf_iterator<char>());
            fried_navmesh::Header header;
            if (bytes.size() < sizeof(header))
            {
                return false;
            }
            std::memcpy(&header, bytes.data(), sizeof(header));
            return std::memcmp(header.m_magic, fried_navmesh::c_magic, sizeof(header.m_magic)) == 0 && header.m_version == fried_navmesh::c_version &&
                   header.m_sourceHash == hash && header.m_dataSize == bytes.size() - sizeof(header) &&
                   header.m_checksum == (uint32_t)fried_navmesh::hashBytes(bytes.data() + sizeof(header), bytes.size() - sizeof(header));
        }
    }

    bool bakeNavigation(const fs::path &assets, const fs::path &path, const fs::path &destination, const ModuleFilter &modules, bool *isDue,
                        std::string *error)
    {
        *isDue = false;
        try
        {
            const Value file = readScene(path, modules);
            std::vector<std::string> instancing;
            std::vector<Value> objects;
            for (const Value &object : listOf(file, "objects"))
            {
                objects.push_back(expand(object, assets, modules, &instancing));
            }
            int count = 0;
            const Value *mesh = nullptr;
            for (const Value &object : objects)
            {
                const Value *found = findMesh(object, &count);
                mesh = mesh ? mesh : found;
            }
            if (!mesh)
            {
                return true;
            }
            if (count > 1)
            {
                std::cerr << "fried_import: " << path.string() << ": has " << count << " NavigationMesh3D, and only the first one is baked\n";
            }

            Scene scene;
            scene.m_isJolt = modules.backendOf("physics3d") == "jolt";
            scene.m_mask = (unsigned int)(long long)numberOf(mesh, "collisionMask", 1);
            for (const Value &object : objects)
            {
                gather(object, World(), true, nullptr, &scene);
            }
            fried_navmesh::Settings settings;
            settings.m_agentRadius = numberOf(mesh, "agentRadius", settings.m_agentRadius);
            settings.m_agentHeight = numberOf(mesh, "agentHeight", settings.m_agentHeight);
            settings.m_maxClimb = numberOf(mesh, "maxClimb", settings.m_maxClimb);
            settings.m_maxSlope = numberOf(mesh, "maxSlope", settings.m_maxSlope);
            settings.m_cellSize = numberOf(mesh, "cellSize", settings.m_cellSize);
            settings.m_cellHeight = numberOf(mesh, "cellHeight", settings.m_cellHeight);

            if (isBakedFrom(destination, fried_navmesh::sourceHash(scene.m_primitives, settings)))
            {
                *isDue = true;
                return true;
            }
            std::vector<unsigned char> bytes;
            bool hasNoFloor = false;
            if (!fried_navmesh::bake(scene.m_primitives, settings, &bytes, error, &hasNoFloor))
            {
                if (!hasNoFloor)
                {
                    return false;
                }
                std::cerr << "fried_import: " << path.string()
                          << ": there is no floor to walk on, so no .navmesh is written. Check that the colliders are static, not triggers and on a layer of "
                             "collisionMask, and agentRadius, agentHeight and maxSlope\n";
                return true;
            }
            fs::create_directories(destination.parent_path());
            std::ofstream stream(destination, std::ios::binary);
            stream.write(reinterpret_cast<const char *>(bytes.data()), (std::streamsize)bytes.size());
            if (!stream)
            {
                *error = "cannot write " + destination.string();
                return false;
            }
            *isDue = true;
            return true;
        }
        catch (const std::string &message)
        {
            *error = message;
            return false;
        }
    }
}

#endif
