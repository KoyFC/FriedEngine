# The directory a project's native/native.cmake runs in, added by fried_add_game(). FRIED_GAME_TARGET and FRIED_PROJECT_DIR are set by the caller.

# The game is position independent on these, so the static libraries linked into it have to be too.
if(NOT VITA AND NOT NINTENDO_3DS AND NOT NINTENDO_DS AND NOT FRIED_CG50 AND NOT FRIED_WEB)
    set(CMAKE_POSITION_INDEPENDENT_CODE ON)
endif()

include("${FRIED_PROJECT_DIR}/native/native.cmake")
