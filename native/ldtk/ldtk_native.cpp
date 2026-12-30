#include "ldtk/ldtk_native.h"

#include "data/yaml.h"
#include "last_error.h"
#include "ldtk/ldtk_convert.h"

#include <algorithm>
#include <cctype>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <system_error>

namespace fs = std::filesystem;

namespace
{
    using Value = fried_import::Value;

    std::vector<std::string> s_converted;
    std::vector<bool> s_isUsed;

    class AssetFiles : public fried_ldtk::Files
    {
    public:
        explicit AssetFiles(fs::path root) : m_root(std::move(root))
        {
        }

        bool exists(const std::string &path) const override
        {
            std::error_code ignored;
            return fs::is_regular_file(m_root / fs::u8path(path), ignored);
        }

        bool read(const std::string &path, std::string *text) const override
        {
            if (!exists(path))
            {
                return false;
            }
            std::ifstream file(m_root / fs::u8path(path), std::ios::binary);
            text->assign(std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>());
            return !file.fail();
        }

    private:
        fs::path m_root;
    };

    // The projects tools/fried_import converts: the .ldtk files under scenes/ that are not in one of LDtk's backups folders.
    std::vector<std::string> findProjects(const fs::path &root)
    {
        std::vector<std::string> projects;
        std::error_code error;
        fs::recursive_directory_iterator entry(root / "scenes", error), end;
        for (; !error && entry != end; entry.increment(error))
        {
            std::string extension = entry->path().extension().u8string();
            std::transform(extension.begin(), extension.end(), extension.begin(), [](unsigned char c) { return (char)std::tolower(c); });
            std::error_code ignored;
            if (extension != ".ldtk" || !entry->is_regular_file(ignored))
            {
                continue;
            }
            fs::path relative = entry->path().lexically_relative(root);
            if (std::find(relative.begin(), relative.end(), fs::path("backups")) == relative.end())
            {
                projects.push_back(relative.generic_u8string());
            }
        }
        std::sort(projects.begin(), projects.end());
        return projects;
    }

    Value text(const std::string &content)
    {
        Value value;
        value.m_kind = Value::Kind::String;
        value.m_string = content;
        return value;
    }

    Value emptyOf(Value::Kind kind)
    {
        Value value;
        value.m_kind = kind;
        return value;
    }

    // {levels: [{name, source, scene}], warnings: [], errors: []}, with no level of a project that has errors.
    Value convertAll(const fs::path &root)
    {
        AssetFiles files(root);
        std::map<std::string, std::string> levelOwners;
        Value levels = emptyOf(Value::Kind::Array);
        Value warnings = emptyOf(Value::Kind::Array);
        Value errors = emptyOf(Value::Kind::Array);
        for (const std::string &project : findProjects(root))
        {
            std::string content;
            fried_ldtk::Result result;
            if (!files.read(project, &content))
            {
                errors.m_array.push_back(text("cannot read " + project));
                continue;
            }
            bool isConverted = fried_ldtk::convert(project, content, files, &levelOwners, &result);
            for (const std::string &warning : result.m_warnings)
            {
                warnings.m_array.push_back(text(project + ": " + warning));
            }
            for (const std::string &error : result.m_errors)
            {
                errors.m_array.push_back(text(project + ": " + error));
            }
            if (!isConverted)
            {
                continue;
            }
            for (fried_ldtk::Scene &scene : result.m_scenes)
            {
                Value level = emptyOf(Value::Kind::Object);
                level.m_object["name"] = text(scene.m_name);
                level.m_object["source"] = text(project);
                level.m_object["scene"] = std::move(scene.m_data);
                levels.m_array.push_back(std::move(level));
            }
        }
        Value all = emptyOf(Value::Kind::Object);
        all.m_object["levels"] = std::move(levels);
        all.m_object["warnings"] = std::move(warnings);
        all.m_object["errors"] = std::move(errors);
        return all;
    }

    bool isHandle(int handle)
    {
        return handle >= 0 && handle < (int)s_converted.size() && s_isUsed[handle];
    }
}

int fried_ldtk_convert_assets(const char *assetRoot)
{
    if (!assetRoot)
    {
        fried_set_last_error("No path given");
        return -1;
    }
    fs::path root = fs::u8path(assetRoot).lexically_normal();
    if (!root.has_filename())
    {
        root = root.parent_path();
    }
    std::string json = fried_import::toJson(convertAll(root));

    for (size_t handle = 0; handle < s_converted.size(); ++handle)
    {
        if (!s_isUsed[handle])
        {
            s_converted[handle] = std::move(json);
            s_isUsed[handle] = true;
            return (int)handle;
        }
    }
    s_converted.push_back(std::move(json));
    s_isUsed.push_back(true);
    return (int)s_converted.size() - 1;
}

int fried_ldtk_get_size(int handle)
{
    return isHandle(handle) ? (int)s_converted[handle].size() : -1;
}

void fried_ldtk_copy(int handle, unsigned char *out)
{
    if (isHandle(handle) && out)
    {
        std::copy(s_converted[handle].begin(), s_converted[handle].end(), out);
    }
}

void fried_ldtk_release(int handle)
{
    if (isHandle(handle))
    {
        s_isUsed[handle] = false;
        std::string().swap(s_converted[handle]);
    }
}
