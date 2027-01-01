# The entry point a game includes to build against Fried Engine:
#
#   include(${CMAKE_CURRENT_SOURCE_DIR}/engine/cmake/FriedEngine.cmake)
#   fried_add_game(my_game)
#
# Paths resolve from this file, not from CMAKE_SOURCE_DIR, so the engine works
# the same as a submodule of a game and as the top-level project.

get_filename_component(FRIED_ENGINE_DIR "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)

# The fxSDK's toolchain file names its platform rather than setting a variable
# of the kind the consoles' toolchains set.
if(FXSDK_PLATFORM_LONG STREQUAL "fxCG50")
    set(FRIED_CG50 TRUE)
endif()

if(EMSCRIPTEN)
    set(FRIED_WEB TRUE)
endif()

# The NDK's toolchain file sets ANDROID.
if(ANDROID)
    set(FRIED_ANDROID TRUE)
endif()

include("${CMAKE_CURRENT_LIST_DIR}/Hxcpp.cmake")
include("${CMAKE_CURRENT_LIST_DIR}/ProjectDisplay.cmake")
include("${CMAKE_CURRENT_LIST_DIR}/ProjectPlatforms.cmake")
include("${CMAKE_CURRENT_LIST_DIR}/ProjectProfile.cmake")
include("${CMAKE_CURRENT_LIST_DIR}/ProjectOptimize.cmake")
include("${CMAKE_CURRENT_LIST_DIR}/BuildJobs.cmake")
include("${CMAKE_CURRENT_LIST_DIR}/AssetImport.cmake")
include("${CMAKE_CURRENT_LIST_DIR}/ProjectModules.cmake")
include("${CMAKE_CURRENT_LIST_DIR}/Box2D.cmake")
include("${CMAKE_CURRENT_LIST_DIR}/Recast.cmake")
include("${CMAKE_CURRENT_LIST_DIR}/Jolt.cmake")

# fried_read_optional_text(<json> <fallback> <max_length> <out_variable> <section> <key>)
#
# A line of packaging text a platform's section may give, or the fallback when
# it does not. One too long for what the package holds is refused at configure
# time rather than cut where nobody can see it.
function(fried_read_optional_text json fallback max_length out_variable section key)
    string(JSON _value ERROR_VARIABLE _error GET "${json}" ${section} ${key})
    if(_error OR _value STREQUAL "")
        set(_value "${fallback}")
    else()
        string(LENGTH "${_value}" _length)
        if(_length GREATER ${max_length})
            message(FATAL_ERROR "project.fried gives ${section}.${key} ${_length} characters, and the package holds ${max_length}.")
        endif()
    endif()
    set(${out_variable} "${_value}" PARENT_SCOPE)
endfunction()

if(VITA)
    include("${CMAKE_CURRENT_LIST_DIR}/Vita.cmake")
elseif(NINTENDO_SWITCH)
    include("${CMAKE_CURRENT_LIST_DIR}/Switch.cmake")
elseif(NINTENDO_3DS)
    include("${CMAKE_CURRENT_LIST_DIR}/3DS.cmake")
elseif(NINTENDO_DS)
    include("${CMAKE_CURRENT_LIST_DIR}/NDS.cmake")
elseif(FRIED_CG50)
    include("${CMAKE_CURRENT_LIST_DIR}/CG50.cmake")
elseif(FRIED_WEB)
    include("${CMAKE_CURRENT_LIST_DIR}/Web.cmake")
elseif(FRIED_ANDROID)
    include("${CMAKE_CURRENT_LIST_DIR}/Android.cmake")
endif()

# devkitPro ships no SDL2 for the 3DS, so it is built from source like the PC's,
# unless FRIED_SYSTEM_SDL2 asks for the packages of packaging/3ds/.
if(NINTENDO_3DS)
    include("${CMAKE_CURRENT_LIST_DIR}/PcDependencies.cmake")
endif()

# gint is the whole platform on the calculator, and libnds on the DS, with no
# SDL2 on top of either.
if(VITA OR NINTENDO_SWITCH OR (NINTENDO_3DS AND FRIED_SYSTEM_SDL2))
    if(VITA)
        include("${CMAKE_CURRENT_LIST_DIR}/VitaDependencies.cmake")
        fried_add_vita_sdl2()
    else()
        find_package(SDL2 REQUIRED CONFIG)
    endif()
    find_package(SDL2_ttf REQUIRED CONFIG)

    if(NINTENDO_SWITCH)
        fried_find_switch_sdl2_module(SDL2_image fried::sdl2_image)
        fried_find_switch_sdl2_module(SDL2_mixer fried::sdl2_mixer)
    else()
        find_package(SDL2_image REQUIRED CONFIG)
        find_package(SDL2_mixer REQUIRED CONFIG)
    endif()
elseif(NOT FRIED_CG50 AND NOT NINTENDO_DS AND NOT FRIED_WEB)
    if(MSVC)
        # Every library in the executable has to agree on it, and static needs no Visual C++ redistributable.
        set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
    endif()

    include("${CMAKE_CURRENT_LIST_DIR}/PcDependencies.cmake")
    fried_add_pc_sdl2(_fried_pc_sdl2_link_targets)
endif()

# VitaSDK's and devkitPro's 3DS freetype packages leave these dependencies
# unnamed, and so does VitaSDK's SDL2.
if(VITA OR (NINTENDO_3DS AND FRIED_SYSTEM_SDL2))
    set_property(TARGET Freetype::Freetype APPEND PROPERTY
        INTERFACE_LINK_LIBRARIES png z bz2
    )
endif()

if(VITA)
    set_property(TARGET SDL2::SDL2-static APPEND PROPERTY
        INTERFACE_LINK_LIBRARIES pthread
    )
endif()

# The 3DS draws through its own GPU library. SDL2's port there has no GPU
# render driver, only a software one.
if(NINTENDO_3DS)
    set(_fried_graphics_backend citro)
else()
    set(_fried_graphics_backend sdl)
endif()

# Meshes drawn with the depth buffer of the GL context SDL's renderer makes, on PC and the Switch, inside the Vita's GXM renderer, and on the 3DS's GPU through citro3d. The web build has no such renderer, and its meshes are drawn as triangles.
if(NINTENDO_3DS)
    set(_fried_mesh_backend citro)
elseif(VITA)
    set(_fried_mesh_backend gxm)
elseif(FRIED_WEB)
    set(_fried_mesh_backend none)
else()
    set(_fried_mesh_backend gl)
endif()

# The calculator has no SDL2 under any of it, so every file that calls SDL has
# a gint sibling there, apart from the renderer, the textures and the fonts,
# which are drawn by the CPU into a frame software_frame_gint.cpp hands them.
if(FRIED_CG50)
    set(_fried_native_sources
        native/platform/application_gint.cpp
        native/platform/clock.cpp
        native/platform/profile.cpp
        native/platform/events_gint.cpp
        native/platform/filesystem_gint.cpp
        native/platform/lz10.cpp
        native/platform/gamepad_gint.cpp
        native/platform/input_gint.cpp
        native/platform/mouse_gint.cpp
        native/platform/touch_gint.cpp
        native/platform/window_gint.cpp
        native/graphics/software_frame_gint.cpp
        native/graphics/renderer_software.cpp
        native/graphics/texture_software.cpp
        native/graphics/font_software.cpp
        native/graphics/pixel_font_gint.cpp
        native/graphics/mesh_none.cpp
        native/audio/device_gint.cpp
        native/audio/sound_gint.cpp
        native/audio/music_gint.cpp
        native/scene/tilemap.cpp
        native/scene/transform2d.cpp
        native/physics/collider_store.cpp
    )
elseif(NINTENDO_DS)
    # The DS draws its top screen with its 3D engine and its bottom one with
    # the calculator's software renderer, rasterizes fonts the way the
    # calculator does, and shares the calculator's files for the input it has
    # nothing of its own for: no keyboard or mouse.
    set(_fried_native_sources
        native/platform/application_nds.cpp
        native/platform/clock_nds.cpp
        native/platform/profile.cpp
        native/platform/console_nds.cpp
        native/platform/events_nds.cpp
        native/platform/filesystem_nds.cpp
        native/platform/lz10.cpp
        native/platform/gamepad_nds.cpp
        native/platform/input_gint.cpp
        native/platform/mouse_gint.cpp
        native/platform/touch_nds.cpp
        native/platform/window_nds.cpp
        native/graphics/renderer_nds.cpp
        native/graphics/texture_nds.cpp
        native/graphics/software_frame_nds.cpp
        native/graphics/renderer_software.cpp
        native/graphics/texture_software.cpp
        native/graphics/font_software.cpp
        native/graphics/pixel_font_nds.cpp
        native/graphics/mesh_nds.cpp
        native/audio/device_nds.cpp
        native/audio/sound_nds.cpp
        native/audio/music_nds.cpp
        native/audio/wave_nds.cpp
        native/scene/tilemap.cpp
        native/scene/transform2d_nds.cpp
        native/physics/collider_store.cpp
    )
else()
    set(_fried_native_sources
        native/platform/application.cpp
        native/platform/clock.cpp
        native/platform/profile.cpp
        native/platform/events.cpp
        native/platform/filesystem.cpp
        native/platform/lz10.cpp
        native/platform/gamepad.cpp
        native/platform/input.cpp
        native/platform/mouse.cpp
        native/platform/touch.cpp
        native/platform/window.cpp
        native/graphics/renderer_${_fried_graphics_backend}.cpp
        native/graphics/texture_${_fried_graphics_backend}.cpp
        native/graphics/font.cpp
        native/graphics/mesh_${_fried_mesh_backend}.cpp
        native/audio/device.cpp
        native/audio/sound.cpp
        native/audio/music.cpp
        native/scene/tilemap.cpp
        native/scene/transform2d.cpp
        native/physics/collider_store.cpp
    )
endif()
# The renderers that are not SDL's answer for textured triangles with a stub, and their textures for one that is not read from a file.
if(FRIED_CG50 OR NINTENDO_DS OR NINTENDO_3DS)
    list(APPEND _fried_native_sources native/graphics/renderer_textured_stub.cpp native/graphics/texture_memory_stub.cpp)
endif()

# A game on a desktop reads the models it is given as they come from other tools, which the asset import tool has not changed when the game is being edited. The rest only load what was imported.
# The editor's player converts the LDtk levels of the project the same way, and no other program links that.
if(VITA OR NINTENDO_SWITCH OR NINTENDO_3DS OR NINTENDO_DS OR FRIED_CG50 OR FRIED_WEB OR FRIED_ANDROID)
    list(APPEND _fried_native_sources native/model/model_native_stub.cpp native/ldtk/ldtk_native_stub.cpp)
else()
    list(APPEND _fried_native_sources native/model/model_native.cpp native/model/model_convert.cpp
        native/ldtk/ldtk_native.cpp native/ldtk/ldtk_convert.cpp native/data/yaml.cpp)
endif()
list(APPEND _fried_native_sources
    native/last_error.cpp
    native/graphics/display.cpp
    native/graphics/draw_batch.cpp
)
list(TRANSFORM _fried_native_sources PREPEND "${FRIED_ENGINE_DIR}/")

# The engine's C++ needs nothing from hxcpp, so it is its own library rather
# than sources folded into every game's executable.
if(NOT TARGET fried_engine)
    add_library(fried_engine STATIC ${_fried_native_sources})

    target_include_directories(fried_engine PUBLIC ${FRIED_ENGINE_DIR}/native)
    target_compile_features(fried_engine PUBLIC cxx_std_17)
    set_target_properties(fried_engine PROPERTIES
        CXX_STANDARD 17
        CXX_STANDARD_REQUIRED ON
    )

    if(FRIED_CG50)
        target_link_libraries(fried_engine PUBLIC Gint::Gint)
        target_compile_definitions(fried_engine PUBLIC FRIED_SOFTWARE_RENDERER FRIED_SOFTWARE_FONT)
    elseif(NINTENDO_DS)
        # NitroFS and FAT, which libnds keeps out of its own library.
        target_link_libraries(fried_engine PUBLIC filesystem fat)
        target_compile_definitions(fried_engine PUBLIC FRIED_SOFTWARE_RENDERER FRIED_SOFTWARE_FONT)
        # The software renderer sits behind renderer_nds.cpp here, under names
        # of its own (graphics/software_names_nds.h).
        set_source_files_properties(
            ${FRIED_ENGINE_DIR}/native/graphics/renderer_software.cpp
            ${FRIED_ENGINE_DIR}/native/graphics/texture_software.cpp
            TARGET_DIRECTORY fried_engine
            PROPERTIES COMPILE_OPTIONS "-include;${FRIED_ENGINE_DIR}/native/graphics/software_names_nds.h"
        )
    elseif(FRIED_WEB)
        target_compile_options(fried_engine PUBLIC ${FRIED_WEB_SDL_FLAGS})
    elseif(VITA OR NINTENDO_3DS)
        target_link_libraries(fried_engine PUBLIC
            SDL2_image::SDL2_image-static
            SDL2_mixer::SDL2_mixer-static
            SDL2_ttf::SDL2_ttf-static
            SDL2::SDL2-static
        )
        if(VITA)
            # The shader compiler is a module loaded at run time, so its stub is weak and the app starts without it.
            target_link_libraries(fried_engine PUBLIC SceGxm_stub SceShaccCg_stub_weak)
        endif()
    elseif(NINTENDO_SWITCH)
        target_link_libraries(fried_engine PUBLIC
            fried::sdl2_image
            fried::sdl2_mixer
            SDL2_ttf::SDL2_ttf-static
            SDL2::SDL2
        )
    else()
        target_link_libraries(fried_engine PUBLIC ${_fried_pc_sdl2_link_targets})

        # The executable this archive links into is a PIE.
        set_target_properties(fried_engine PROPERTIES POSITION_INDEPENDENT_CODE ON)
    endif()

    if(VITA OR NINTENDO_3DS)
        target_compile_options(fried_engine PRIVATE -Wno-psabi)
    endif()

    if(NINTENDO_3DS)
        target_link_libraries(fried_engine PUBLIC citro2d citro3d)

        # The vertex shader meshes are drawn with, built by picasso and linked in.
        ctr_add_shader_library(mesh_citro ${FRIED_ENGINE_DIR}/native/graphics/mesh_citro.v.pica)
        enable_language(ASM)
        dkp_add_embedded_binary_library(mesh_citro_shader mesh_citro)
        target_link_libraries(fried_engine PUBLIC mesh_citro_shader)
    endif()

    add_library(fried::engine ALIAS fried_engine)
endif()

# fried_add_project_native(<target> <project_dir>)
#
# Includes the project's native/native.cmake when it has one. See docs/architecture/project-native.md.
function(fried_add_project_native target_name project_dir)
    set(_native_file "${project_dir}/native/native.cmake")

    # Only here so that the next build configures again once the file appears or goes.
    file(GLOB _native_files CONFIGURE_DEPENDS "${_native_file}")
    if(NOT EXISTS "${_native_file}")
        return()
    endif()

    target_include_directories(${target_name} PRIVATE "${project_dir}/native")
    # hxcpp does not work as C++20, which a library linked to the game may otherwise raise it to.
    if(MSVC)
        target_compile_options(${target_name} PRIVATE $<$<COMPILE_LANGUAGE:CXX>:/std:c++17>)
    else()
        target_compile_options(${target_name} PRIVATE $<$<COMPILE_LANGUAGE:CXX>:-std=gnu++17>)
    endif()

    set(FRIED_GAME_TARGET ${target_name})
    set(FRIED_PROJECT_DIR "${project_dir}")
    get_target_property(_engine_sources ${target_name} SOURCES)

    # A directory of its own, so that what native.cmake sets for a whole directory stays out of the engine and the game.
    add_subdirectory("${FRIED_ENGINE_DIR}/cmake/project_native" "${CMAKE_CURRENT_BINARY_DIR}/fried_native")

    # The editor player's precompiled hxcpp.h is for the generated code, not for sources the project adds to the game.
    get_target_property(_project_sources ${target_name} SOURCES)
    list(REMOVE_ITEM _project_sources ${_engine_sources})
    if(_project_sources)
        set_source_files_properties(${_project_sources} TARGET_DIRECTORY ${target_name} PROPERTIES SKIP_PRECOMPILE_HEADERS ON)
    endif()
endfunction()

# fried_add_game(<target> [PROJECT_DIR <dir>] [GENERATED_DIR <dir>] [EDITOR_PLAYER])
#
# Builds the game rooted at the calling directory, in the layout every Fried
# project has: build/cpp from its own `haxe build.hxml`, project.fried, assets/
# and, for the Vita, sce_sys/. The editor builds a project's own editor player
# from outside the project, which is what the two keywords are for, and
# EDITOR_PLAYER leaves the project's display out, since the editor draws the
# picture one to one and shows the display as a frame of its own.
function(fried_add_game target_name)
    cmake_parse_arguments(PARSE_ARGV 1 _game "EDITOR_PLAYER" "PROJECT_DIR;GENERATED_DIR" "")
    get_filename_component(_engine_dir "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/.." ABSOLUTE)

    if(NOT _game_PROJECT_DIR)
        set(_game_PROJECT_DIR ${CMAKE_CURRENT_SOURCE_DIR})
    endif()
    if(NOT _game_GENERATED_DIR)
        set(_game_GENERATED_DIR ${_game_PROJECT_DIR}/build/cpp)
    endif()
    get_filename_component(_project_root "${_game_PROJECT_DIR}" ABSOLUTE)

    set(_generated_dir ${_game_GENERATED_DIR})
    set(_project_file ${_game_PROJECT_DIR}/project.fried)
    set(_engine_assets ${_engine_dir}/assets)
    set(_game_assets ${_game_PROJECT_DIR}/assets)

    fried_project_json(${_project_file} _project_json)
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ${_project_file})

    if(VITA)
        set(_platform vita)
    elseif(NINTENDO_SWITCH)
        set(_platform switch)
    elseif(NINTENDO_3DS)
        set(_platform 3ds)
    elseif(NINTENDO_DS)
        set(_platform nds)
    elseif(FRIED_CG50)
        set(_platform cg50)
    elseif(FRIED_WEB)
        set(_platform web)
    elseif(FRIED_ANDROID)
        set(_platform android)
    else()
        set(_platform pc)
    endif()

    # The editor's player reads the clock as a Float, which a 32-bit float holds to a couple of minutes, so it is always built with doubles.
    if(_game_EDITOR_PLAYER)
        set(FRIED_FLOAT32 OFF)
    else()
        fried_read_project_precision("${_project_json}" ${_platform} FRIED_FLOAT32)
    endif()
    if(FRIED_FLOAT32)
        target_compile_definitions(fried_engine PUBLIC FRIED_FLOAT32)
    endif()

    fried_add_hxcpp_executable(${target_name} ${_generated_dir})
    if(_game_EDITOR_PLAYER)
        target_precompile_headers(${target_name} PRIVATE "$<$<COMPILE_LANGUAGE:CXX>:${HXCPP_INCLUDE_DIR}/hxcpp.h>")
    endif()
    target_link_libraries(${target_name} PRIVATE fried::engine)
    fried_apply_project_optimize(${target_name} "${_project_json}" ${_platform} "${_game_EDITOR_PLAYER}")

    # SDL's JNI functions are only called from Java, so nothing in the game pulls them out of the archive.
    if(FRIED_ANDROID)
        target_link_options(${target_name} PRIVATE
            "LINKER:--whole-archive" "$<TARGET_FILE:SDL2::SDL2-static>" "LINKER:--no-whole-archive"
        )
    endif()

    # The editor player is a computer build of any project, whatever it declares.
    fried_read_project_platforms("${_project_json}" _declared_platforms)
    if(NOT _game_EDITOR_PLAYER)
        fried_require_declared_platform(${_platform} "${_declared_platforms}")
    endif()
    fried_check_declared_platforms("${_declared_platforms}" ${_platform} "${_engine_assets}" "${_game_assets}")

    if(NOT _game_EDITOR_PLAYER)
        fried_warn_degraded_modules("${_project_json}" ${_platform})
    endif()
    fried_link_profile_modules(${target_name} "${_project_json}" ${_platform} "${_game_EDITOR_PLAYER}")
    fried_add_project_native(${target_name} "${_project_root}")

    # The editor's player reads the assets as they are, which is what the editor shows.
    if(NOT _game_EDITOR_PLAYER)
        fried_import_assets(${target_name} ${_platform} "${_engine_assets}" "${_game_assets}")
    endif()

    # The renderer applies the display, so it is compiled into the engine rather than the game.
    fried_read_project_display("${_project_json}" ${_platform} _display_mode _display_width _display_height _display_filter)
    if(_game_EDITOR_PLAYER)
        set(_display_mode default)
        set(_display_filter nearest)
    endif()
    if(NOT _display_mode STREQUAL "default")
        string(SUBSTRING ${_display_mode} 0 1 _initial)
        string(TOUPPER ${_initial} _initial)
        string(SUBSTRING ${_display_mode} 1 -1 _rest)
        target_compile_definitions(fried_engine PRIVATE
            FRIED_DISPLAY_MODE=FriedDisplayMode::${_initial}${_rest}
            FRIED_DISPLAY_WIDTH=${_display_width}
            FRIED_DISPLAY_HEIGHT=${_display_height}
        )
    endif()
    if(_display_filter STREQUAL "linear")
        target_compile_definitions(fried_engine PRIVATE FRIED_DISPLAY_LINEAR_FILTER)
    endif()

    if(VITA)
        string(JSON _name GET "${_project_json}" name)
        string(JSON _version GET "${_project_json}" version)
        string(JSON _title_id GET "${_project_json}" platforms vita titleId)

        fried_add_vita_vpk(${target_name}
            NAME "${_name}"
            TITLE_ID ${_title_id}
            VERSION ${_version}
            SCE_SYS ${_game_PROJECT_DIR}/sce_sys
            ENGINE_ASSETS ${_engine_assets}
            GAME_ASSETS ${_game_assets}
        )
    elseif(NINTENDO_SWITCH)
        # A .nro's metadata is the identity project.fried already declares, so
        # the Switch adds no keys of its own.
        string(JSON _name GET "${_project_json}" name)
        string(JSON _organization GET "${_project_json}" organization)
        string(JSON _version GET "${_project_json}" version)

        fried_add_switch_nro(${target_name}
            NAME "${_name}"
            AUTHOR "${_organization}"
            VERSION ${_version}
            ICON ${_game_PROJECT_DIR}/switch/icon.jpg
            ENGINE_ASSETS ${_engine_assets}
            GAME_ASSETS ${_game_assets}
        )
    elseif(NINTENDO_3DS)
        # The SMDH carries the same identity as the Switch's .nro. Its
        # description line shows the version unless "3ds.description" says
        # otherwise, which an SMDH holds up to 128 characters of.
        string(JSON _name GET "${_project_json}" name)
        string(JSON _organization GET "${_project_json}" organization)
        string(JSON _version GET "${_project_json}" version)
        fried_profile_text("${_project_json}" "Version ${_version}" 128 _description 3ds description)

        fried_add_3ds_3dsx(${target_name}
            NAME "${_name}"
            DESCRIPTION "${_description}"
            AUTHOR "${_organization}"
            ICON ${_game_PROJECT_DIR}/3ds/icon.png
            ENGINE_ASSETS ${_engine_assets}
            GAME_ASSETS ${_game_assets}
        )
    elseif(NINTENDO_DS)
        # The banner's three lines are the same identity the 3DS's SMDH shows,
        # unless "nds.subtitle1" and "nds.subtitle2" give the second and third.
        string(JSON _name GET "${_project_json}" name)
        string(JSON _organization GET "${_project_json}" organization)
        string(JSON _version GET "${_project_json}" version)
        fried_profile_text("${_project_json}" "${_organization}" 31 _subtitle1 nds subtitle1)
        fried_profile_text("${_project_json}" "Version ${_version}" 31 _subtitle2 nds subtitle2)

        fried_add_nds_rom(${target_name}
            NAME "${_name}"
            SUBTITLE1 "${_subtitle1}"
            SUBTITLE2 "${_subtitle2}"
            ICON ${_game_PROJECT_DIR}/nds/icon.bmp
            ENGINE_ASSETS ${_engine_assets}
            GAME_ASSETS ${_game_assets}
        )
    elseif(FRIED_CG50)
        # The game's folder on the calculator is named after it, and the
        # engine resolves its assets and user data inside that folder.
        string(JSON _name GET "${_project_json}" name)
        target_compile_definitions(fried_engine PRIVATE "FRIED_CG50_DIRECTORY=\"${_name}\"")

        fried_add_cg50_g3a(${target_name}
            NAME "${_name}"
            ICON_UNSELECTED ${_game_PROJECT_DIR}/cg50/icon-uns.png
            ICON_SELECTED ${_game_PROJECT_DIR}/cg50/icon-sel.png
            ENGINE_ASSETS ${_engine_assets}
            GAME_ASSETS ${_game_assets}
        )
    elseif(FRIED_WEB)
        string(JSON _name GET "${_project_json}" name)

        fried_add_web_page(${target_name}
            NAME "${_name}"
            ENGINE_ASSETS ${_engine_assets}
            GAME_ASSETS ${_game_assets}
        )
        fried_precompress_web(${target_name})
    elseif(FRIED_ANDROID)
        # The APK carries the identity project.fried declares, with "android.package" naming it on the device, "android.versionCode" the number stores compare, and "android.orientation" the way it is held.
        string(JSON _name GET "${_project_json}" name)
        string(JSON _organization GET "${_project_json}" organization)
        string(JSON _version GET "${_project_json}" version)
        string(JSON _version_code ERROR_VARIABLE _version_code_error GET "${_project_json}" platforms android versionCode)
        if(_version_code_error)
            set(_version_code 1)
        endif()
        fried_read_android_package("${_project_json}" "${_organization}" "${_name}" _package)
        fried_read_android_orientation("${_project_json}" _orientation _sdl_orientations)
        target_compile_definitions(fried_engine PRIVATE "FRIED_ANDROID_ORIENTATIONS=\"${_sdl_orientations}\"")

        fried_add_android_apk(${target_name}
            NAME "${_name}"
            PACKAGE ${_package}
            VERSION "${_version}"
            VERSION_CODE ${_version_code}
            ORIENTATION ${_orientation}
            ICON ${_game_PROJECT_DIR}/android/icon.png
            ENGINE_ASSETS ${_engine_assets}
            GAME_ASSETS ${_game_assets}
        )
    else()
        # Its own ALL target rather than a POST_BUILD command: POST_BUILD only
        # fires when the target relinks, so an edited asset would never arrive.
        fried_imported_dir("${_engine_assets}" _engine_copy)
        fried_imported_dir("${_game_assets}" _game_copy)
        add_custom_target(${target_name}_assets ALL
            COMMAND ${CMAKE_COMMAND} -E copy_directory
                ${_engine_copy}
                $<TARGET_FILE_DIR:${target_name}>/assets/engine
            COMMAND ${CMAKE_COMMAND} -E copy_directory
                ${_game_copy}
                $<TARGET_FILE_DIR:${target_name}>/assets/game
            COMMENT "Copying the engine and game asset roots next to the executable"
        )
        add_dependencies(${target_name}_assets ${target_name})
        fried_depend_on_import(${target_name}_assets)
    endif()
endfunction()
