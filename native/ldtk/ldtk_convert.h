#pragma once

#include "data/value.h"

#include <map>
#include <string>
#include <vector>

// Turns an LDtk project into the data of one scene for each of its levels (docs/architecture/ldtk.md). Text goes in and scenes come out: the caller reads the project and writes what it wants of the result.
namespace fried_ldtk
{
    // The files of one asset root, named by their path from it with forward slashes.
    class Files
    {
    public:
        virtual ~Files() = default;
        virtual bool exists(const std::string &path) const = 0;
        virtual bool read(const std::string &path, std::string *text) const = 0;
    };

    struct Scene
    {
        std::string m_name;
        fried_import::Value m_data;
    };

    struct Result
    {
        std::vector<Scene> m_scenes;
        std::vector<std::string> m_warnings;
        std::vector<std::string> m_errors;
    };

    // Converts the project at a path of the asset root, such as "scenes/world.ldtk", whose text is given. Its sidecar, its level files and the scenes its entities instance are read through the files. levelOwners holds the project of every level converted so far, which is how two projects are kept from naming the same scene. Returns false, with errors, when the scenes must not be used.
    bool convert(const std::string &path, const std::string &text, const Files &files, std::map<std::string, std::string> *levelOwners, Result *result);
}
