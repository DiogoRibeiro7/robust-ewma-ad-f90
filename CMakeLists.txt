cmake_minimum_required(VERSION 3.18)
project(robust_ewma_ad_f90 LANGUAGES Fortran VERSION 0.1.0)


# Options
option(BUILD_TESTING "Build tests" ON)


list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/cmake")
include(FortranWarnings)


# Library
add_library(ewma_ad src/ewma_ad.f90)
set_target_properties(ewma_ad PROPERTIES
Fortran_MODULE_DIRECTORY ${CMAKE_BINARY_DIR}/mod
)


# Demo app
add_executable(demo app/demo_ewma_ad.f90)
target_link_libraries(demo PRIVATE ewma_ad)


# Tests (simple CTest harness)
if(BUILD_TESTING)
include(CTest)
add_executable(test_basic tests/test_basic.f90)
target_link_libraries(test_basic PRIVATE ewma_ad)
add_test(NAME test_basic COMMAND test_basic)
endif()
