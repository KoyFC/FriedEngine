# The jolt backend of the physics3d module (modules.json): Jolt Physics, C++17
# under the MIT license, built from its sources here instead of through its own
# CMake project, which builds samples and tests. The stub is what a platform
# links when it does not use the backend but the game's code still refers to it.

set(FRIED_JOLT_VERSION 5.7.0)
set(FRIED_JOLT_SHA256 9a0a405f2375dc4bd9f72486c56e1cbc7794c6a62e42fc48fadea45dfc93dacc)
get_filename_component(_fried_jolt_engine_dir "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)

# Where the sources are unpacked: once for every build tree if there is a cache, like the PC dependencies.
function(_fried_jolt_sources out_directory)
    if(FRIED_DEPS_CACHE)
        set(_root "${FRIED_DEPS_CACHE}")
    elseif(DEFINED ENV{XDG_CACHE_HOME})
        set(_root "$ENV{XDG_CACHE_HOME}/fried-engine/deps")
    elseif(CMAKE_HOST_WIN32)
        set(_root "$ENV{LOCALAPPDATA}/fried-engine/deps")
    else()
        set(_root "$ENV{HOME}/.cache/fried-engine/deps")
    endif()
    set(_source "${_root}/jolt-${FRIED_JOLT_VERSION}")

    if(NOT EXISTS "${_source}/Jolt/Jolt.h")
        set(_archive "${_root}/jolt-${FRIED_JOLT_VERSION}.tar.gz")
        message(STATUS "Downloading Jolt Physics ${FRIED_JOLT_VERSION}")
        file(DOWNLOAD "https://github.com/jrouwe/JoltPhysics/archive/refs/tags/v${FRIED_JOLT_VERSION}.tar.gz" "${_archive}"
            EXPECTED_HASH SHA256=${FRIED_JOLT_SHA256}
            STATUS _status
        )
        list(GET _status 0 _code)
        if(NOT _code EQUAL 0)
            file(REMOVE "${_archive}")
            message(FATAL_ERROR "Jolt Physics ${FRIED_JOLT_VERSION} could not be downloaded: ${_status}")
        endif()
        file(REMOVE_RECURSE "${_root}/jolt-unpack")
        file(ARCHIVE_EXTRACT INPUT "${_archive}" DESTINATION "${_root}/jolt-unpack")
        file(REMOVE_RECURSE "${_source}")
        file(RENAME "${_root}/jolt-unpack/JoltPhysics-${FRIED_JOLT_VERSION}" "${_source}")
        file(REMOVE_RECURSE "${_root}/jolt-unpack")
    endif()
    set(${out_directory} "${_source}" PARENT_SCOPE)
endfunction()

# fried_link_module_jolt(<target>)
function(fried_link_module_jolt target_name)
    if(NOT TARGET fried_jolt)
        _fried_jolt_sources(_source)
        file(GLOB_RECURSE _jolt_files "${_source}/Jolt/*.cpp")
        # What runs on a GPU or draws, which nothing here uses.
        list(FILTER _jolt_files EXCLUDE REGEX "/Jolt/(Compute|Shaders)/")
        set(_fried_jolt_console OFF)
        if(NINTENDO_SWITCH OR NINTENDO_3DS OR VITA)
            set(_fried_jolt_console ON)
            # Jolt knows none of these systems: PlatformBlue.h gives it what it needs, and the one thread the engine steps on needs no pool.
            list(FILTER _jolt_files EXCLUDE REGEX "/Jolt/Core/JobSystem(ThreadPool|WithBarrier)\\.cpp$")
        endif()
        add_library(fried_jolt STATIC ${_jolt_files})
        target_include_directories(fried_jolt PUBLIC "${_source}")
        target_compile_features(fried_jolt PUBLIC cxx_std_17)
        if(_fried_jolt_console)
            target_compile_definitions(fried_jolt PUBLIC JPH_PLATFORM_BLUE)
            target_include_directories(fried_jolt BEFORE PUBLIC "${_fried_jolt_engine_dir}/cmake/jolt")
        endif()
        # These change the layout of what Jolt's headers declare, so the code that includes them is built with them too.
        target_compile_definitions(fried_jolt PUBLIC JPH_CROSS_PLATFORM_DETERMINISTIC JPH_OBJECT_LAYER_BITS=32)
        # Its 130 files are built in a few, since a generator that does not limit its jobs, such as the editor's, would start them all at once.
        set_target_properties(fried_jolt PROPERTIES CXX_VISIBILITY_PRESET hidden VISIBILITY_INLINES_HIDDEN ON POSITION_INDEPENDENT_CODE ON
            UNITY_BUILD ON UNITY_BUILD_BATCH_SIZE 24)
        if(VITA)
            # vita-elf-create cannot read the position independent code's relocations.
            set_target_properties(fried_jolt PROPERTIES POSITION_INDEPENDENT_CODE OFF)
        endif()
        if(NOT MSVC)
            # Jolt's results are the same on every machine only without fused multiply-adds.
            target_compile_options(fried_jolt PRIVATE -ffp-contract=off -w)
        endif()
    endif()
    target_sources(${target_name} PRIVATE "${_fried_jolt_engine_dir}/native/modules/jolt/jolt_world.cpp")
    target_link_libraries(${target_name} PRIVATE fried_jolt)
endfunction()

# fried_link_module_jolt_stub(<target>)
function(fried_link_module_jolt_stub target_name)
    target_sources(${target_name} PRIVATE "${_fried_jolt_engine_dir}/native/modules/jolt/jolt_stub.cpp")
endfunction()
