# Runs tools/fried_import over the two asset roots so every platform stages
# the files its sidecars ask for: "sprite.png.import" next to "sprite.png".
#
# The tool is built for the machine doing the build, whatever the target's
# toolchain, and it runs at configure time too, so the imported files exist
# for the packaging steps that list them, as well as before every build so an
# edited asset or sidecar arrives.

# fried_build_import_tool(<out_tool_var> [<with_recast>])
#
# Builds tools/fried_import for this machine and gives the path of the program.
# Reading project.fried needs it, since CMake cannot read YAML, so it exists
# before the assets are imported and for the editor's player too. with_recast
# builds it with what bakes navigation meshes, or without, and a call that does
# not say leaves it as it was, since which modules a project uses is only known
# once the tool has read it.
function(fried_build_import_tool out_tool)
    get_filename_component(_engine_dir "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/.." ABSOLUTE)
    set(_tool_dir ${CMAKE_BINARY_DIR}/fried_import_tool)

    # The tool runs on this machine, and a cross toolchain such as the NDK's exports its own compiler as CXX to every process CMake starts on the first configure, which would build the tool with a compiler that does not match this machine's headers. A tool tree an earlier configure made with that compiler is started again.
    set(_host_env ${CMAKE_COMMAND} -E env --unset=CC --unset=CXX --unset=CFLAGS --unset=CXXFLAGS --unset=LDFLAGS)
    if(CMAKE_CROSSCOMPILING AND EXISTS ${_tool_dir}/CMakeCache.txt)
        file(STRINGS ${_tool_dir}/CMakeCache.txt _cached_compiler REGEX "^CMAKE_CXX_COMPILER:")
        string(FIND "${_cached_compiler}" "${CMAKE_CXX_COMPILER}" _cached_from_target)
        if(NOT _cached_from_target EQUAL -1)
            file(REMOVE_RECURSE ${_tool_dir})
        endif()
    endif()

    set(_options "")
    set(_changed FALSE)
    if(ARGC GREATER 1)
        set(_cached "")
        if(EXISTS ${_tool_dir}/CMakeCache.txt)
            file(STRINGS ${_tool_dir}/CMakeCache.txt _cached REGEX "^FRIED_IMPORT_RECAST:BOOL=")
        endif()
        if(NOT _cached STREQUAL "FRIED_IMPORT_RECAST:BOOL=${ARGV1}")
            set(_changed TRUE)
        endif()
        set(_options -DFRIED_IMPORT_RECAST=${ARGV1})
        if(FRIED_DEPS_CACHE)
            list(APPEND _options -DFRIED_DEPS_CACHE=${FRIED_DEPS_CACHE})
        endif()
    endif()

    # A configured tool tree regenerates itself when the tool's own CMakeLists.txt changes, so it is only configured when there is none or an option changes, and one that fails to build is made again from nothing.
    foreach(_attempt 1 2)
        set(_configured 0)
        if(_changed OR NOT EXISTS ${_tool_dir}/CMakeCache.txt)
            execute_process(
                COMMAND ${_host_env} ${CMAKE_COMMAND} -S ${_engine_dir}/tools/fried_import -B ${_tool_dir} ${_options}
                RESULT_VARIABLE _configured
                OUTPUT_QUIET
                ERROR_VARIABLE _tool_log
            )
        endif()
        set(_built 1)
        if(_configured EQUAL 0)
            execute_process(
                COMMAND ${_host_env} ${CMAKE_COMMAND} --build ${_tool_dir}
                RESULT_VARIABLE _built
                OUTPUT_QUIET
                ERROR_VARIABLE _tool_log
            )
        endif()
        if(_configured EQUAL 0 AND _built EQUAL 0)
            break()
        endif()
        file(REMOVE_RECURSE ${_tool_dir})
    endforeach()
    if(NOT _configured EQUAL 0 OR NOT _built EQUAL 0)
        message(FATAL_ERROR "The asset import tool could not be built for this machine, which takes a C++17 compiler:\n${_tool_log}")
    endif()
    set(${out_tool} ${_tool_dir}/fried_import PARENT_SCOPE)
endfunction()

get_filename_component(FRIED_MODULES_MANIFEST "${CMAKE_CURRENT_LIST_DIR}/../modules.json" ABSOLUTE)

# fried_project_json(<project_file> <out_json_var>)
#
# The text of project.fried as JSON, which string(JSON ...) reads, with the
# platforms as a map of profiles and each profile's modules resolved.
function(fried_project_json project_file out_json)
    fried_build_import_tool(_tool)
    set(_json_file ${CMAKE_BINARY_DIR}/project.json)
    execute_process(
        COMMAND ${_tool} --project-json ${project_file} ${_json_file} ${FRIED_MODULES_MANIFEST}
        RESULT_VARIABLE _read
        ERROR_VARIABLE _read_log
    )
    if(NOT _read EQUAL 0)
        message(FATAL_ERROR "${_read_log}")
    endif()
    if(_read_log)
        message(WARNING "${_read_log}")
    endif()
    file(READ ${_json_file} _json)
    set(${out_json} "${_json}" PARENT_SCOPE)
endfunction()

# fried_import_assets(<target> <platform> <engine_assets> <game_assets>)
#
# Adds <target>_import and remembers where each root's imported copy is for
# fried_imported_dir(). The copies are under the build tree, a folder per root.
function(fried_import_assets target_name platform engine_assets game_assets)
    set(_with_recast OFF)
    file(READ ${CMAKE_BINARY_DIR}/modules.json _modules)
    string(JSON _navigation ERROR_VARIABLE _no_navigation GET "${_modules}" active navigation3d)
    if(_navigation STREQUAL "recast")
        set(_with_recast ON)
    endif()
    fried_build_import_tool(_tool ${_with_recast})
    set(_imported ${CMAKE_BINARY_DIR}/imported)

    foreach(_root engine game)
        set(_source ${${_root}_assets})
        # The tool only makes the folder when it writes a file, and the copy of it expects one even from an empty root.
        file(MAKE_DIRECTORY ${_imported}/${_root})
        execute_process(
            COMMAND ${_tool} --platform ${platform} --in ${_source} --out ${_imported}/${_root} --modules ${CMAKE_BINARY_DIR}/modules.json --modules-manifest ${FRIED_MODULES_MANIFEST}
            RESULT_VARIABLE _imported_ok
            ERROR_VARIABLE _import_log
        )
        if(_import_log)
            message(WARNING "${_import_log}")
        endif()
        if(NOT _imported_ok EQUAL 0)
            message(FATAL_ERROR "Importing the ${_root} assets failed")
        endif()
        string(MD5 _key "${_source}")
        set_property(GLOBAL PROPERTY FRIED_IMPORTED_${_key} ${_imported}/${_root})
    endforeach()

    add_custom_target(${target_name}_import ALL
        COMMAND ${_tool} --platform ${platform} --in ${engine_assets} --out ${_imported}/engine --modules ${CMAKE_BINARY_DIR}/modules.json --modules-manifest ${FRIED_MODULES_MANIFEST}
        COMMAND ${_tool} --platform ${platform} --in ${game_assets} --out ${_imported}/game --modules ${CMAKE_BINARY_DIR}/modules.json --modules-manifest ${FRIED_MODULES_MANIFEST}
        COMMENT "Importing the assets for ${platform}"
        VERBATIM
    )
    set_property(GLOBAL PROPERTY FRIED_IMPORT_TARGET ${target_name}_import)
endfunction()

# fried_imported_dir(<assets_dir> <out_var>)
#
# Where the imported copy of an asset root is, or the root itself when nothing
# was imported, as for the editor's player.
function(fried_imported_dir assets_dir out_var)
    string(MD5 _key "${assets_dir}")
    get_property(_dir GLOBAL PROPERTY FRIED_IMPORTED_${_key})
    if(_dir)
        set(${out_var} ${_dir} PARENT_SCOPE)
    else()
        set(${out_var} ${assets_dir} PARENT_SCOPE)
    endif()
endfunction()

# fried_depend_on_import(<target>)
#
# Makes a target wait for the import, when there is one.
function(fried_depend_on_import target_name)
    get_property(_import GLOBAL PROPERTY FRIED_IMPORT_TARGET)
    if(_import)
        add_dependencies(${target_name} ${_import})
    endif()
endfunction()
