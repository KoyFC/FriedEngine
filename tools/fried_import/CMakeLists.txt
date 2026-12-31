cmake_minimum_required(VERSION 3.16)
project(fried_import CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release)
endif()

add_executable(fried_import main.cpp ../../native/data/yaml.cpp ../../native/ldtk/ldtk_convert.cpp project_profiles.cpp modules.cpp scene_compile.cpp migrate_scenes.cpp lz10.cpp ../../native/platform/lz10.cpp import_settings.cpp image_import.cpp audio_import.cpp font_import.cpp ../../native/model/model_convert.cpp navigation_bake.cpp)
target_include_directories(fried_import PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/../../native/third_party ${CMAKE_CURRENT_SOURCE_DIR}/../../native)

# Set when a project uses the recast backend of navigation3d, so navigation meshes can be baked.
option(FRIED_IMPORT_RECAST "Build with Recast" OFF)
if(FRIED_IMPORT_RECAST)
    include(${CMAKE_CURRENT_SOURCE_DIR}/../../cmake/Recast.cmake)
    fried_link_module_recast_editor(fried_import)
    _fried_recast_library(fried_detour Detour)
    target_link_libraries(fried_import PRIVATE fried_detour)
    target_compile_definitions(fried_import PRIVATE FRIED_IMPORT_RECAST FRIED_NAV_NO_C_API)
endif()
