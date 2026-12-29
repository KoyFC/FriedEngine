add_library(sandbox_counter STATIC "${CMAKE_CURRENT_LIST_DIR}/counter.cpp")
target_compile_features(sandbox_counter PRIVATE cxx_std_20)
target_link_libraries(${FRIED_GAME_TARGET} PRIVATE sandbox_counter)
