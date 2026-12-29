cmake_minimum_required(VERSION 3.20)

project(fried_sandbox_app LANGUAGES CXX)

include(${CMAKE_CURRENT_SOURCE_DIR}/../cmake/FriedEngine.cmake)

fried_add_game(fried_sandbox_app)
