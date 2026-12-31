cmake_minimum_required(VERSION 3.16)
project(navigation_test CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

include(${CMAKE_CURRENT_SOURCE_DIR}/../../../cmake/Recast.cmake)

add_executable(navigation_test navigation_test.cpp)
target_include_directories(navigation_test PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/../../../native)
fried_link_module_recast(navigation_test)
fried_link_module_recast_editor(navigation_test)
