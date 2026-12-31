#pragma once

#include "modules.h"

#include <filesystem>
#include <string>

namespace fried_import
{
    // Writes the .navmesh of a scene that has a NavigationMesh3D, from the static colliders of the scene and of what it instances. isDue is true when the scene has a file to keep at destination, which is left alone while what it is baked from stays the same.
    bool bakeNavigation(const std::filesystem::path &assets, const std::filesystem::path &scene, const std::filesystem::path &destination,
                        const ModuleFilter &modules, bool *isDue, std::string *error);
}
