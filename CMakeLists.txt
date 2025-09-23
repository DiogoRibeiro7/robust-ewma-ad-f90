cmake_minimum_required(VERSION 3.18)

project(robust_ewma_ad_f90 
    LANGUAGES Fortran 
    VERSION 0.2.0
    DESCRIPTION "Modern Fortran implementation of streaming EWMA anomaly detection"
    HOMEPAGE_URL "https://github.com/diogoribeiro7/robust-ewma-ad-f90")

# Set default build type if not specified
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE "Release" CACHE STRING 
        "Choose the type of build: Debug Release RelWithDebInfo MinSizeRel" FORCE)
endif()

# Options
option(BUILD_TESTING "Build tests" ON)
option(BUILD_BENCHMARKS "Build performance benchmarks" OFF)
option(BUILD_EXAMPLES "Build additional examples" OFF)
option(BUILD_DOCUMENTATION "Build documentation with FORD" OFF)
option(ENABLE_OPENMP "Enable OpenMP for parallel processing" OFF)
option(ENABLE_COARRAYS "Enable Coarray Fortran features" OFF)
option(ENABLE_STATIC_ANALYSIS "Enable static analysis tools" OFF)

# Include modules
list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/cmake")
include(FortranWarnings)
include(GNUInstallDirs)

# Compiler-specific settings
if(CMAKE_Fortran_COMPILER_ID MATCHES "GNU")
    set(CMAKE_Fortran_FLAGS "${CMAKE_Fortran_FLAGS} -fimplicit-none")
    if(CMAKE_BUILD_TYPE MATCHES "Debug")
        set(CMAKE_Fortran_FLAGS_DEBUG "-g -O0 -fcheck=all -fbacktrace -ffpe-trap=invalid,zero,overflow")
    endif()
    if(CMAKE_BUILD_TYPE MATCHES "Release")
        set(CMAKE_Fortran_FLAGS_RELEASE "-O3 -march=native -funroll-loops")
    endif()
elseif(CMAKE_Fortran_COMPILER_ID MATCHES "Intel")
    if(CMAKE_BUILD_TYPE MATCHES "Debug")
        set(CMAKE_Fortran_FLAGS_DEBUG "-g -O0 -check all -traceback -fpe0")
    endif()
    if(CMAKE_BUILD_TYPE MATCHES "Release")
        set(CMAKE_Fortran_FLAGS_RELEASE "-O3 -xHost -unroll")
    endif()
endif()

# OpenMP support
if(ENABLE_OPENMP)
    find_package(OpenMP REQUIRED)
    if(OpenMP_Fortran_FOUND)
        message(STATUS "OpenMP found: ${OpenMP_Fortran_VERSION}")
    endif()
endif()

# Coarray support
if(ENABLE_COARRAYS)
    if(CMAKE_Fortran_COMPILER_ID MATCHES "GNU")
        set(CMAKE_Fortran_FLAGS "${CMAKE_Fortran_FLAGS} -fcoarray=single")
        message(STATUS "Coarray Fortran enabled (single-image mode)")
    endif()
endif()

# Create module directory
file(MAKE_DIRECTORY ${CMAKE_BINARY_DIR}/mod)

# Main library
add_library(ewma_ad src/ewma_ad.f90)
set_target_properties(ewma_ad PROPERTIES
    Fortran_MODULE_DIRECTORY ${CMAKE_BINARY_DIR}/mod
    VERSION ${PROJECT_VERSION}
    SOVERSION ${PROJECT_VERSION_MAJOR}
)

# Add OpenMP if enabled
if(ENABLE_OPENMP AND OpenMP_Fortran_FOUND)
    target_link_libraries(ewma_ad PUBLIC OpenMP::OpenMP_Fortran)
endif()

# Include directories for module files
target_include_directories(ewma_ad PUBLIC 
    $<BUILD_INTERFACE:${CMAKE_BINARY_DIR}/mod>
    $<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>
)

# Demo application
add_executable(demo app/demo_ewma_ad.f90)
target_link_libraries(demo PRIVATE ewma_ad)

# Additional examples
if(BUILD_EXAMPLES)
    add_subdirectory(examples)
endif()

# Testing
if(BUILD_TESTING)
    enable_testing()
    include(CTest)
    
    # Basic functionality test
    add_executable(test_basic tests/test_basic.f90)
    target_link_libraries(test_basic PRIVATE ewma_ad)
    add_test(NAME test_basic COMMAND test_basic)
    
    # Comprehensive test suite
    add_executable(test_comprehensive tests/test_comprehensive.f90)
    target_link_libraries(test_comprehensive PRIVATE ewma_ad)
    add_test(NAME test_comprehensive COMMAND test_comprehensive)
    
    # Performance regression test
    add_executable(test_performance tests/test_performance.f90)
    target_link_libraries(test_performance PRIVATE ewma_ad)
    add_test(NAME test_performance COMMAND test_performance)
    
    # Memory test with Valgrind (if available)
    find_program(VALGRIND_PROGRAM valgrind)
    if(VALGRIND_PROGRAM)
        add_test(NAME test_memory 
                 COMMAND ${VALGRIND_PROGRAM} --error-exitcode=1 --leak-check=full 
                         $<TARGET_FILE:test_basic>)
    endif()
endif()

# Benchmarks
if(BUILD_BENCHMARKS)
    add_subdirectory(benchmarks)
endif()

# Static analysis
if(ENABLE_STATIC_ANALYSIS)
    # Find static analysis tools
    find_program(FLINT_PROGRAM flint)
    find_program(FORCHECK_PROGRAM forcheck)
    
    if(FLINT_PROGRAM)
        add_custom_target(static_analysis_flint
            COMMAND ${FLINT_PROGRAM} ${CMAKE_CURRENT_SOURCE_DIR}/src/*.f90
            COMMENT "Running FLINT static analysis")
    endif()
endif()

# Documentation with FORD
if(BUILD_DOCUMENTATION)
    find_program(FORD_PROGRAM ford)
    if(FORD_PROGRAM)
        configure_file(${CMAKE_CURRENT_SOURCE_DIR}/doc/ford_config.md.in
                      ${CMAKE_CURRENT_BINARY_DIR}/ford_config.md @ONLY)
        add_custom_target(docs
            COMMAND ${FORD_PROGRAM} ${CMAKE_CURRENT_BINARY_DIR}/ford_config.md
            WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}
            COMMENT "Building documentation with FORD")
    else()
        message(WARNING "FORD not found - documentation target will not be available")
    endif()
endif()

# Installation
install(TARGETS ewma_ad
    EXPORT ewma_ad-targets
    LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR}
    ARCHIVE DESTINATION ${CMAKE_INSTALL_LIBDIR}
    RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR}
)

# Install module files
install(DIRECTORY ${CMAKE_BINARY_DIR}/mod/
    DESTINATION ${CMAKE_INSTALL_INCLUDEDIR}
    FILES_MATCHING PATTERN "*.mod"
)

# Install demo
install(TARGETS demo
    RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR}
)

# Install headers and module files for development
install(EXPORT ewma_ad-targets
    FILE ewma_ad-targets.cmake
    NAMESPACE ewma_ad::
    DESTINATION ${CMAKE_INSTALL_LIBDIR}/cmake/ewma_ad
)

# Create config file
include(CMakePackageConfigHelpers)
configure_package_config_file(
    ${CMAKE_CURRENT_SOURCE_DIR}/cmake/ewma_ad-config.cmake.in
    ${CMAKE_CURRENT_BINARY_DIR}/ewma_ad-config.cmake
    INSTALL_DESTINATION ${CMAKE_INSTALL_LIBDIR}/cmake/ewma_ad
)

write_basic_package_version_file(
    ${CMAKE_CURRENT_BINARY_DIR}/ewma_ad-config-version.cmake
    VERSION ${PROJECT_VERSION}
    COMPATIBILITY SameMajorVersion
)

install(FILES
    ${CMAKE_CURRENT_BINARY_DIR}/ewma_ad-config.cmake
    ${CMAKE_CURRENT_BINARY_DIR}/ewma_ad-config-version.cmake
    DESTINATION ${CMAKE_INSTALL_LIBDIR}/cmake/ewma_ad
)

# CPack configuration for packaging
set(CPACK_PACKAGE_NAME "robust-ewma-ad-f90")
set(CPACK_PACKAGE_VERSION ${PROJECT_VERSION})
set(CPACK_PACKAGE_DESCRIPTION_SUMMARY "${PROJECT_DESCRIPTION}")
set(CPACK_PACKAGE_VENDOR "Diogo Ribeiro")
set(CPACK_PACKAGE_CONTACT "diogo.ribeiro@example.com")
set(CPACK_RESOURCE_FILE_LICENSE "${CMAKE_CURRENT_SOURCE_DIR}/LICENSE")
set(CPACK_RESOURCE_FILE_README "${CMAKE_CURRENT_SOURCE_DIR}/README.md")

# Platform-specific packaging
if(UNIX)
    set(CPACK_GENERATOR "TGZ;DEB")
    set(CPACK_DEBIAN_PACKAGE_DEPENDS "gfortran (>= 9.0), cmake (>= 3.18)")
    set(CPACK_DEBIAN_PACKAGE_SECTION "science")
elseif(WIN32)
    set(CPACK_GENERATOR "ZIP;NSIS")
endif()

include(CPack)

# Print configuration summary
message(STATUS "")
message(STATUS "Configuration Summary:")
message(STATUS "  Project: ${PROJECT_NAME} ${PROJECT_VERSION}")
message(STATUS "  Build type: ${CMAKE_BUILD_TYPE}")
message(STATUS "  Fortran compiler: ${CMAKE_Fortran_COMPILER_ID} ${CMAKE_Fortran_COMPILER_VERSION}")
message(STATUS "  Install prefix: ${CMAKE_INSTALL_PREFIX}")
message(STATUS "")
message(STATUS "Features:")
message(STATUS "  Testing: ${BUILD_TESTING}")
message(STATUS "  Benchmarks: ${BUILD_BENCHMARKS}")
message(STATUS "  Examples: ${BUILD_EXAMPLES}")
message(STATUS "  Documentation: ${BUILD_DOCUMENTATION}")
message(STATUS "  OpenMP: ${ENABLE_OPENMP}")
message(STATUS "  Coarrays: ${ENABLE_COARRAYS}")
message(STATUS "  Static Analysis: ${ENABLE_STATIC_ANALYSIS}")
message(STATUS "")
