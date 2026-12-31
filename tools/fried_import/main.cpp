// fried_import --platform <pc|vita|switch|3ds|nds|cg50|web|android> --in <assets> --out <imported>
//
// Writes the assets of a folder into another as a platform wants them. A file
// with a sidecar, "sprite.png.import", is converted as the sidecar says for
// that platform, and every other file is copied. Sidecars are not copied. A
// file that is already as new as what it comes from is left alone, each level of
// an LDtk project under scenes/ becomes a scene (native/ldtk), and
// whatever is left in the destination that no longer comes from anything is
// removed.
#include "audio_import.h"
#include "font_import.h"
#include "image_import.h"
#include "import_settings.h"
#include "lz10.h"
#include "platform/lz10.h"
#include "data/yaml.h"
#include "ldtk/ldtk_convert.h"
#include "model/model_convert.h"
#include "migrate_scenes.h"
#include "modules.h"
#include "navigation_bake.h"
#include "project_profiles.h"
#include "scene_compile.h"

#include <map>
#include <algorithm>
#include <cctype>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <iterator>
#include <set>
#include <sstream>

namespace fs = std::filesystem;

namespace
{
    // The platforms that rasterize text themselves with stb_truetype, which reads a whole font file into RAM and nothing from a font's variation or substitution tables.
    bool usesSoftwareText(const std::string &platform)
    {
        return platform == "nds" || platform == "cg50";
    }

    std::string lowerExtension(const fs::path &path)
    {
        std::string extension = path.extension().string();
        std::transform(extension.begin(), extension.end(), extension.begin(), [](unsigned char c) { return (char)std::tolower(c); });
        return extension;
    }

    bool readFile(const fs::path &path, std::vector<unsigned char> *bytes)
    {
        std::ifstream stream(path, std::ios::binary);
        if (!stream)
        {
            return false;
        }
        bytes->assign(std::istreambuf_iterator<char>(stream), std::istreambuf_iterator<char>());
        return true;
    }

    bool writeFile(const fs::path &path, const std::vector<unsigned char> &bytes)
    {
        fs::create_directories(path.parent_path());
        std::ofstream stream(path, std::ios::binary | std::ios::trunc);
        stream.write((const char *)bytes.data(), (std::streamsize)bytes.size());
        return (bool)stream;
    }

    bool isModel(const std::string &extension)
    {
        return extension == ".obj" || extension == ".gltf" || extension == ".glb";
    }

    void warnAboutModelSize(const std::string &platform, const fs::path &relative, const fried_model::Result &model)
    {
        if (platform == "nds" && (model.m_triangleCount > 2048 || model.m_vertexCount > 6144))
        {
            std::cerr << "fried_import: " << relative.string() << " has " << model.m_triangleCount << " triangles and " << model.m_vertexCount
                      << " vertices, and the DS draws 2048 polygons and 6144 vertices in a frame\n";
        }
    }

    bool isUpToDate(const fs::path &destination, const fs::path &source, const fs::path &sidecar)
    {
        std::error_code ignored;
        if (!fs::exists(destination, ignored))
        {
            return false;
        }
        fs::file_time_type built = fs::last_write_time(destination, ignored);
        if (built < fs::last_write_time(source, ignored))
        {
            return false;
        }
        return sidecar.empty() || built >= fs::last_write_time(sidecar, ignored);
    }
}

// The name of the scene a .scene.yaml or .scene.json file holds, or empty for any other file.
std::string sceneNameOf(const fs::path &path)
{
    std::string name = path.filename().string();
    for (const char *suffix : {".scene.yaml", ".scene.json"})
    {
        std::string end = suffix;
        if (name.size() > end.size() && name.compare(name.size() - end.size(), end.size(), end) == 0)
        {
            return name.substr(0, name.size() - end.size());
        }
    }
    return std::string();
}

// What a platform's own rule compresses: the files the engine reads through Filesystem.readBytes, which unpacks them, and the fonts the software text of the DS and the calculator reads itself.
bool engineCanUnpack(const std::string &extension, const std::string &platform)
{
    return extension == ".fscene" || isModel(extension) || extension == ".html" || extension == ".css" || (extension == ".ttf" && usesSoftwareText(platform));
}

// Unpacking holds the packed and the unpacked file in memory at once, which the DS and the calculator have the least of, so nothing is compressed unless a sidecar asks for it.
bool compressesByDefault(const std::string &)
{
    return false;
}

struct CompressionTotals
{
    size_t m_before = 0;
    size_t m_after = 0;
};

// Applies the rule to the bytes of a file about to be written, and keeps them packed when that saves a tenth or, if asked for, anything.
void compressForPlatform(const std::string &platform, int rule, const std::string &extension, const fs::path &relative, std::vector<unsigned char> *bytes,
                         CompressionTotals *totals)
{
    if (rule == 1 || (rule == 0 && !compressesByDefault(platform)))
    {
        return;
    }
    if (!engineCanUnpack(extension, platform))
    {
        if (rule == 2)
        {
            std::cerr << "fried_import: " << relative.string() << " cannot be compressed, since the engine reads this kind of file itself, so it is written as it is\n";
        }
        return;
    }
    std::vector<unsigned char> packed = fried_import::compressLz10(*bytes);
    if (packed.empty() || (rule == 0 ? packed.size() * 10 > bytes->size() * 9 : packed.size() >= bytes->size()))
    {
        return;
    }
    totals->m_before += bytes->size();
    totals->m_after += packed.size();
    *bytes = std::move(packed);
}

// The .fscene of the data of a scene, without the components the platform leaves out, compressed as scenes are.
bool compileSceneData(const std::string &platform, const std::string &source, const std::string &name, const fs::path &destination, fried_import::Value *scene,
                      const fried_import::ModuleFilter &modules, CompressionTotals *totals, std::vector<unsigned char> *bytes, std::string *error)
{
    std::map<std::string, int> leftOut;
    fried_import::removeLeftOutComponents(scene, modules, &leftOut);
    for (const auto &[owner, count] : leftOut)
    {
        std::cerr << "fried_import: " << source << ": left out " << count << " component" << (count == 1 ? "" : "s") << " of " << owner << ", which " << modules.platform() << " does not use\n";
    }
    if (!fried_import::compileScene(*scene, name, bytes, error))
    {
        return false;
    }
    compressForPlatform(platform, 0, ".fscene", destination.filename(), bytes, totals);
    return true;
}

bool compileSceneFile(const std::string &platform, const fs::path &source, const std::string &name, const fs::path &destination, CompressionTotals *totals,
                      const fried_import::ModuleFilter &modules)
{
    std::string other = source.extension() == ".yaml" ? ".scene.json" : ".scene.yaml";
    if (fs::exists(source.parent_path() / (name + other)))
    {
        std::cerr << "fried_import: " << source.string() << ": the scene " << name << " has both a .scene.yaml and a .scene.json file, which is one too many\n";
        return false;
    }
    std::ifstream stream(source, std::ios::binary);
    std::stringstream text;
    text << stream.rdbuf();
    fried_import::Value scene;
    std::string error;
    std::vector<unsigned char> bytes;
    if (!fried_import::parseYaml(text.str(), &scene, &error) || !compileSceneData(platform, source.string(), name, destination, &scene, modules, totals, &bytes, &error))
    {
        std::cerr << "fried_import: " << source.string() << ":" << error << "\n";
        return false;
    }
    return writeFile(destination, bytes);
}

bool sameValue(const fried_import::Value &a, const fried_import::Value &b)
{
    using Kind = fried_import::Value::Kind;
    if (a.m_kind != b.m_kind)
    {
        return false;
    }
    switch (a.m_kind)
    {
    case Kind::Null: return true;
    case Kind::Bool: return a.m_bool == b.m_bool;
    case Kind::Number: return a.m_number == b.m_number && a.m_isInteger == b.m_isInteger;
    case Kind::String: return a.m_string == b.m_string;
    case Kind::Array:
        if (a.m_array.size() != b.m_array.size())
        {
            return false;
        }
        for (size_t i = 0; i < a.m_array.size(); ++i)
        {
            if (!sameValue(a.m_array[i], b.m_array[i]))
            {
                return false;
            }
        }
        return true;
    case Kind::Object:
        if (a.m_object.size() != b.m_object.size())
        {
            return false;
        }
        for (const auto &pair : a.m_object)
        {
            const fried_import::Value *other = b.find(pair.first);
            if (!other || !sameValue(pair.second, *other))
            {
                return false;
            }
        }
        return true;
    }
    return false;
}

std::string trimmed(std::string text)
{
    while (!text.empty() && std::isspace((unsigned char)text.back()))
    {
        text.pop_back();
    }
    return text;
}

std::string readText(const fs::path &path)
{
    std::ifstream stream(path, std::ios::binary);
    std::stringstream text;
    text << stream.rdbuf();
    return text.str();
}

// A case is name.yaml with the value it must give in name.json, or error-name.yaml with the message in error-name.txt.
int runCheckYaml(const std::string &directory)
{
    int failures = 0, checked = 0;
    std::vector<fs::path> files;
    for (const fs::directory_entry &entry : fs::directory_iterator(directory))
    {
        if (entry.path().extension() == ".yaml")
        {
            files.push_back(entry.path());
        }
    }
    std::sort(files.begin(), files.end());
    for (const fs::path &file : files)
    {
        ++checked;
        std::string name = file.stem().string();
        fried_import::Value parsed;
        std::string error;
        bool parsedOk = fried_import::parseYaml(readText(file), &parsed, &error);
        if (name.rfind("error-", 0) == 0)
        {
            fs::path expected = file;
            expected.replace_extension(".txt");
            if (parsedOk || error != trimmed(readText(expected)))
            {
                std::cerr << "FAIL " << name << ": expected the error \"" << trimmed(readText(expected)) << "\", got " << (parsedOk ? "a value" : "\"" + error + "\"") << "\n";
                ++failures;
            }
            continue;
        }
        fs::path expected = file;
        expected.replace_extension(".json");
        fried_import::Value wanted;
        std::string expectedError;
        if (!fried_import::parseYaml(readText(expected), &wanted, &expectedError))
        {
            std::cerr << "FAIL " << name << ": the expected JSON is wrong: " << expectedError << "\n";
            ++failures;
        }
        else if (!parsedOk || !sameValue(parsed, wanted))
        {
            std::cerr << "FAIL " << name << ": " << (parsedOk ? "the value differs from the JSON" : error) << "\n";
            ++failures;
        }
    }
    std::cerr << checked << " YAML cases, " << failures << " failed\n";
    return failures == 0 ? 0 : 1;
}

int runProjectJson(const std::string &input, const std::string &output, const std::string &manifestPath)
{
    fried_import::Value value;
    std::string error;
    if (!fried_import::parseYaml(readText(input), &value, &error))
    {
        std::cerr << input << ":" << error << "\n";
        return 1;
    }
    if (value.m_kind != fried_import::Value::Kind::Object)
    {
        std::cerr << input << " must hold a map of keys and values\n";
        return 1;
    }
    if (fried_import::normalizeProfiles(&value, &error))
    {
        std::cerr << input << " uses the old per-platform layout; saving it from the editor upgrades it\n";
    }
    if (!error.empty())
    {
        std::cerr << error << "\n";
        return 1;
    }
    if (!manifestPath.empty())
    {
        fried_import::Value manifest;
        if (!fried_import::parseYaml(readText(manifestPath), &manifest, &error))
        {
            std::cerr << manifestPath << ":" << error << "\n";
            return 1;
        }
        if (!fried_import::resolveModules(&value, manifest, &error))
        {
            std::cerr << error << "\n";
            return 1;
        }
    }
    std::string json = fried_import::toJson(value);
    std::vector<unsigned char> bytes(json.begin(), json.end());
    return writeFile(output, bytes) ? 0 : 1;
}

class AssetFiles : public fried_ldtk::Files
{
public:
    explicit AssetFiles(fs::path root) : m_root(std::move(root))
    {
    }

    bool exists(const std::string &path) const override
    {
        std::error_code ignored;
        return fs::is_regular_file(m_root / path, ignored);
    }

    bool read(const std::string &path, std::string *text) const override
    {
        std::vector<unsigned char> bytes;
        if (!exists(path) || !readFile(m_root / path, &bytes))
        {
            return false;
        }
        text->assign(bytes.begin(), bytes.end());
        return true;
    }

private:
    fs::path m_root;
};

// Writes a scene for each level of the projects, only where it changes what is there: what a level comes from is not one file whose date could be compared.
int convertLdtkProjects(const std::string &platform, const fs::path &input, const fs::path &output, const std::vector<std::string> &projects,
                        const fried_import::ModuleFilter &modules, CompressionTotals *totals, std::set<fs::path> *expected)
{
    AssetFiles files(input);
    std::map<std::string, std::string> levelOwners;
    int failures = 0;
    for (const std::string &project : projects)
    {
        std::string source = (input / project).string();
        std::string text;
        fried_ldtk::Result result;
        if (!files.read(project, &text))
        {
            std::cerr << "fried_import: cannot read " << source << "\n";
            ++failures;
            continue;
        }
        bool isConverted = fried_ldtk::convert(project, text, files, &levelOwners, &result);
        for (const std::string &warning : result.m_warnings)
        {
            std::cerr << "fried_import: " << source << ": " << warning << "\n";
        }
        for (const std::string &error : result.m_errors)
        {
            std::cerr << "fried_import: " << source << ": " << error << "\n";
        }
        if (!isConverted)
        {
            ++failures;
            continue;
        }
        for (fried_ldtk::Scene &scene : result.m_scenes)
        {
            fs::path destination = output / "scenes" / (scene.m_name + ".fscene");
            expected->insert(destination.lexically_normal());
            std::vector<unsigned char> bytes, existing;
            std::string error;
            if (!compileSceneData(platform, source + ": level " + scene.m_name, scene.m_name, destination, &scene.m_data, modules, totals, &bytes, &error))
            {
                std::cerr << "fried_import: " << source << ": level " << scene.m_name << ": " << error << "\n";
                ++failures;
            }
            else if ((!readFile(destination, &existing) || existing != bytes) && !writeFile(destination, bytes))
            {
                std::cerr << "fried_import: cannot write " << destination.string() << "\n";
                ++failures;
            }
        }
    }
    return failures;
}

int runCheckLz(const std::string &path)
{
    std::vector<unsigned char> bytes, unpacked;
    if (!readFile(path, &bytes))
    {
        std::cerr << "cannot read " << path << "\n";
        return 1;
    }
    std::vector<unsigned char> packed = fried_import::compressLz10(bytes);
    if (packed.empty())
    {
        std::cerr << path << ": nothing to compress\n";
        return bytes.empty() ? 0 : 1;
    }
    int size = fried_lz10_unpacked_size(packed.data(), (int)packed.size());
    unpacked.resize((size_t)size);
    if (size < 0 || !fried_lz10_unpack(packed.data(), (int)packed.size(), unpacked.data(), size) || unpacked != bytes)
    {
        std::cerr << "FAIL " << path << "\n";
        return 1;
    }
    std::cerr << "ok " << path << " " << bytes.size() << " -> " << packed.size() << "\n";
    return 0;
}

int main(int argc, char **argv)
{
    if (argc == 3 && std::string(argv[1]) == "migrate-scenes")
    {
        return fried_import::runMigrateScenes(argv[2]);
    }
    if (argc == 3 && std::string(argv[1]) == "--check-lz")
    {
        return runCheckLz(argv[2]);
    }
    if (argc == 3 && std::string(argv[1]) == "--check-yaml")
    {
        return runCheckYaml(argv[2]);
    }
    if ((argc == 4 || argc == 5) && std::string(argv[1]) == "--project-json")
    {
        return runProjectJson(argv[2], argv[3], argc == 5 ? argv[4] : "");
    }
    std::string platform, input, output, activeModules, modulesManifest;
    for (int index = 1; index + 1 < argc; index += 2)
    {
        std::string flag = argv[index];
        (flag == "--platform" ? platform : flag == "--in" ? input : flag == "--out" ? output : flag == "--modules" ? activeModules : flag == "--modules-manifest" ? modulesManifest : flag) = argv[index + 1];
    }
    if (platform.empty() || input.empty() || output.empty())
    {
        std::cerr << "usage: fried_import --platform <platform> --in <assets> --out <imported>\n";
        return 2;
    }

    fried_import::ModuleFilter modules;
    if (!activeModules.empty() && !modulesManifest.empty())
    {
        std::string moduleError;
        if (!modules.load(platform, modulesManifest, activeModules, &moduleError))
        {
            std::cerr << "fried_import: " << moduleError << "\n";
            return 1;
        }
    }

    std::set<fs::path> expected;
    CompressionTotals totals;
    std::map<std::string, int> leftOutAssets;
    std::vector<std::string> ldtkProjects;
    int failures = 0;
    std::error_code error;
    for (const fs::directory_entry &entry : fs::recursive_directory_iterator(input, error))
    {
        if (!entry.is_regular_file() || lowerExtension(entry.path()) == ".import")
        {
            continue;
        }
        fs::path relative = fs::relative(entry.path(), input);
        std::string fileType = lowerExtension(entry.path());
        if (fileType == ".ldtk" || fileType == ".ldtkl")
        {
            // LDtk's own copies of a project are in a backups folder.
            if (fileType == ".ldtk" && std::find(relative.begin(), relative.end(), fs::path("backups")) == relative.end())
            {
                if (*relative.begin() == fs::path("scenes"))
                {
                    ldtkProjects.push_back(relative.generic_string());
                }
                else
                {
                    std::cerr << "fried_import: " << entry.path().string() << ": not under scenes/, so it is not converted\n";
                }
            }
            continue;
        }
        std::string leftOutBy = modules.leavesOutAsset(relative.generic_string());
        if (!leftOutBy.empty())
        {
            ++leftOutAssets[leftOutBy];
            continue;
        }
        fs::path destination = fs::path(output) / relative;
        std::string sceneName = sceneNameOf(entry.path());
        if (!sceneName.empty())
        {
            destination = fs::path(output) / relative.parent_path() / (sceneName + ".fscene");
        }
        expected.insert(destination.lexically_normal());

        // Baked from more than the scene's file, so it is worked out each time and written when what it comes from changed.
        if (!sceneName.empty() && modules.backendOf("navigation3d") == "recast")
        {
            fs::path navmesh = fs::path(destination).replace_extension(".navmesh");
            bool isDue = false;
            std::string navigationError;
            if (!fried_import::bakeNavigation(input, entry.path(), navmesh, modules, &isDue, &navigationError))
            {
                std::cerr << "fried_import: " << entry.path().string() << ": " << navigationError << "\n";
                ++failures;
            }
            if (isDue)
            {
                expected.insert(navmesh.lexically_normal());
            }
        }

        fs::path sidecar = entry.path();
        sidecar += ".import";
        bool hasSidecar = fs::exists(sidecar);
        std::string extension = lowerExtension(entry.path());
        // A model depends on more files than itself, so it is read each time and only written when it changed.
        // A scene is compiled against the modules the platform uses, so a change of them rebuilds it.
        std::error_code timeError;
        bool isOlderThanModules = !sceneName.empty() && !activeModules.empty() && fs::exists(destination, timeError) &&
                                  fs::last_write_time(destination, timeError) < fs::last_write_time(activeModules, timeError);
        if (!isModel(extension) && !isOlderThanModules && isUpToDate(destination, entry.path(), hasSidecar ? sidecar : fs::path()))
        {
            continue;
        }

        if (!sceneName.empty())
        {
            if (!compileSceneFile(platform, entry.path(), sceneName, destination, &totals, modules))
            {
                ++failures;
            }
            continue;
        }

        fried_import::Settings settings;
        std::string message;
        if (hasSidecar)
        {
            std::ifstream stream(sidecar);
            std::stringstream text;
            text << stream.rdbuf();
            if (!fried_import::parseSettings(text.str(), platform, &settings, &message))
            {
                std::cerr << "fried_import: " << sidecar.string() << ": " << message << ", copied as it is\n";
                settings = fried_import::Settings();
            }
        }

        std::vector<unsigned char> source, converted;
        if (!readFile(entry.path(), &source))
        {
            std::cerr << "fried_import: cannot read " << entry.path().string() << "\n";
            ++failures;
            continue;
        }
        const std::vector<unsigned char> *result = &source;
        std::string warning;
        bool engineMadeIt = false;
        if (isModel(extension))
        {
            fried_model::Options options;
            options.m_stripImages = platform == "cg50";
            options.m_extract = [&](const std::vector<unsigned char> &png, const std::string &name) {
                std::string safe = name;
                std::replace_if(safe.begin(), safe.end(), [](unsigned char c) { return !std::isalnum(c) && c != '-' && c != '_'; }, '_');
                fs::path image = destination;
                image += "." + safe + ".png";
                expected.insert(image.lexically_normal());
                if (!writeFile(image, png))
                {
                    return std::string();
                }
                return image.filename().string();
            };
            fried_model::Result model;
            if (fried_model::convert(entry.path().string(), options, &model, &message))
            {
                converted = model.m_bytes;
                result = &converted;
                engineMadeIt = true;
                for (const std::string &text : model.m_warnings)
                {
                    std::cerr << "fried_import: " << relative.string() << ": " << text << "\n";
                }
                warnAboutModelSize(platform, relative, model);
                std::vector<unsigned char> existing;
                if (readFile(destination, &existing) && existing == converted)
                {
                    continue;
                }
            }
            else
            {
                std::cerr << "fried_import: " << relative.string() << ": " << message << ", copied as it is\n";
            }
        }
        else if (extension == ".png" && settings.m_hasImage && fried_import::changesImage(settings.m_image))
        {
            if (fried_import::convertImage(source, settings.m_image, &converted, &warning, &message))
            {
                result = &converted;
            }
            else
            {
                std::cerr << "fried_import: " << relative.string() << ": " << message << ", copied as it is\n";
            }
        }
        else if (extension == ".wav" && settings.m_hasAudio && fried_import::changesAudio(settings.m_audio))
        {
            if (fried_import::convertWav(source, settings.m_audio, &converted, &message))
            {
                result = &converted;
            }
            else
            {
                std::cerr << "fried_import: " << relative.string() << ": " << message << ", copied as it is\n";
            }
        }
        else if (extension == ".ttf" && usesSoftwareText(platform))
        {
            if (fried_import::stripFontTables(source, &converted, &message))
            {
                result = &converted;
            }
            else
            {
                std::cerr << "fried_import: " << relative.string() << " " << message << ", copied as it is\n";
            }
        }
        else if (hasSidecar && ((settings.m_hasImage && extension != ".png") || (settings.m_hasAudio && extension != ".wav")))
        {
            warning = "has settings that only apply to PNG images and WAV sounds, so it is copied as it is";
        }
        if (!warning.empty())
        {
            std::cerr << "fried_import: " << relative.string() << " " << warning << "\n";
        }
        std::vector<unsigned char> packed;
        if (!isModel(extension) || engineMadeIt)
        {
            packed = *result;
            size_t before = totals.m_before;
            compressForPlatform(platform, settings.m_compress, extension, relative, &packed, &totals);
            if (totals.m_before != before)
            {
                result = &packed;
            }
        }
        if (!writeFile(destination, *result))
        {
            std::cerr << "fried_import: cannot write " << destination.string() << "\n";
            ++failures;
        }
    }

    std::sort(ldtkProjects.begin(), ldtkProjects.end());
    failures += convertLdtkProjects(platform, input, output, ldtkProjects, modules, &totals, &expected);

    for (const auto &[reason, count] : leftOutAssets)
    {
        std::cerr << "fried_import: " << input << ": left out " << count << " file" << (count == 1 ? "" : "s") << " " << reason << "\n";
    }
    if (totals.m_before > 0)
    {
        std::cerr << "fried_import: " << output << " compressed " << (totals.m_before + 1023) / 1024 << " KB into " << (totals.m_after + 1023) / 1024 << " KB\n";
    }
    if (fs::exists(output))
    {
        std::vector<fs::path> stale;
        for (const fs::directory_entry &entry : fs::recursive_directory_iterator(output))
        {
            if (entry.is_regular_file() && !expected.count(entry.path().lexically_normal()))
            {
                stale.push_back(entry.path());
            }
        }
        for (const fs::path &path : stale)
        {
            fs::remove(path);
        }
    }
    return failures == 0 ? 0 : 1;
}
