# The recast backend of the navigation3d module (modules.json): Recast and
# Detour under the Zlib license, built from their sources here instead of
# through their own CMake project, which also builds a demo and tests. A game
# links only Detour, which finds paths. Recast, which makes the navigation
# meshes, is linked by fried_import and by the editor's player. The stub is what
# a platform links when it does not use the backend but the game's code still
# refers to it.

set(FRIED_RECAST_VERSION 1.6.0)
set(FRIED_RECAST_SHA256 d48ca0121962fa0639502c0f56c4e3ae72f98e55d88727225444f500775c0074)
get_filename_component(_fried_recast_engine_dir "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)

# Where the sources are unpacked: once for every build tree if there is a cache, like the PC dependencies.
function(fried_recast_sources out_directory)
    if(FRIED_DEPS_CACHE)
        set(_root "${FRIED_DEPS_CACHE}")
    elseif(DEFINED ENV{XDG_CACHE_HOME})
        set(_root "$ENV{XDG_CACHE_HOME}/fried-engine/deps")
    elseif(CMAKE_HOST_WIN32)
        set(_root "$ENV{LOCALAPPDATA}/fried-engine/deps")
    else()
        set(_root "$ENV{HOME}/.cache/fried-engine/deps")
    endif()
    set(_source "${_root}/recastnavigation-${FRIED_RECAST_VERSION}")

    if(NOT EXISTS "${_source}/Detour/Include/DetourNavMesh.h")
        set(_archive "${_root}/recastnavigation-${FRIED_RECAST_VERSION}.tar.gz")
        message(STATUS "Downloading Recast Navigation ${FRIED_RECAST_VERSION}")
        file(DOWNLOAD "https://github.com/recastnavigation/recastnavigation/archive/refs/tags/v${FRIED_RECAST_VERSION}.tar.gz" "${_archive}"
            EXPECTED_HASH SHA256=${FRIED_RECAST_SHA256}
            STATUS _status
        )
        list(GET _status 0 _code)
        if(NOT _code EQUAL 0)
            file(REMOVE "${_archive}")
            message(FATAL_ERROR "Recast Navigation ${FRIED_RECAST_VERSION} could not be downloaded: ${_status}")
        endif()
        file(REMOVE_RECURSE "${_root}/recast-unpack")
        file(ARCHIVE_EXTRACT INPUT "${_archive}" DESTINATION "${_root}/recast-unpack")
        file(REMOVE_RECURSE "${_source}")
        file(RENAME "${_root}/recast-unpack/recastnavigation-${FRIED_RECAST_VERSION}" "${_source}")
        file(REMOVE_RECURSE "${_root}/recast-unpack")
    endif()
    set(${out_directory} "${_source}" PARENT_SCOPE)
endfunction()

# _fried_recast_library(<target> <part>): Detour or Recast as a static library.
function(_fried_recast_library target_name part)
    if(TARGET ${target_name})
        return()
    endif()
    fried_recast_sources(_source)
    file(GLOB _files "${_source}/${part}/Source/*.cpp")
    add_library(${target_name} STATIC ${_files})
    target_include_directories(${target_name} PUBLIC "${_source}/${part}/Include")
    set_target_properties(${target_name} PROPERTIES CXX_VISIBILITY_PRESET hidden VISIBILITY_INLINES_HIDDEN ON POSITION_INDEPENDENT_CODE ON)
    if(VITA)
        # vita-elf-create cannot read the position independent code's relocations.
        set_target_properties(${target_name} PROPERTIES POSITION_INDEPENDENT_CODE OFF)
    endif()
    if(NOT MSVC)
        target_compile_options(${target_name} PRIVATE -ffp-contract=off -w)
    endif()
endfunction()

# fried_link_module_recast(<target>)
function(fried_link_module_recast target_name)
    _fried_recast_library(fried_detour Detour)
    target_sources(${target_name} PRIVATE "${_fried_recast_engine_dir}/native/modules/recast/navigation_world.cpp")
    target_link_libraries(${target_name} PRIVATE fried_detour)
endfunction()

# fried_link_module_recast_editor(<target>): what only the editor's player adds, to bake.
function(fried_link_module_recast_editor target_name)
    _fried_recast_library(fried_recast Recast)
    target_sources(${target_name} PRIVATE "${_fried_recast_engine_dir}/native/modules/recast/navmesh_bake.cpp")
    target_link_libraries(${target_name} PRIVATE fried_recast)
endfunction()

# fried_link_module_recast_stub(<target>)
function(fried_link_module_recast_stub target_name)
    target_sources(${target_name} PRIVATE "${_fried_recast_engine_dir}/native/modules/recast/navigation_stub.cpp")
endfunction()
