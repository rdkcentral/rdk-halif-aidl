# This file provides a collection of environment settings required when invoking CMake from build_modules.sh. It is
# needed because build_modules.sh does not follow standard CMake conventions for cross-compilation and toolchain
# handling, so these settings compensate for that gap.

set(CMAKE_FIND_ROOT_PATH "${CMAKE_PREFIX_PATH};${CMAKE_SOURCE_DIR}/out/build;${CMAKE_SOURCE_DIR}/out/target;${CMAKE_FIND_ROOT_PATH}")
list(PREPEND CMAKE_PROGRAM_PATH "${CMAKE_SOURCE_DIR}/build-tools/linux_binder_idl/out/host/bin")
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
    set(CMAKE_INSTALL_PREFIX "${CMAKE_SOURCE_DIR}/out/target" CACHE PATH "Install prefix" FORCE)
endif()
if(NOT DEFINED CMAKE_INSTALL_LIBDIR)
    set(CMAKE_INSTALL_LIBDIR "lib/rdk-halif-aidl")
endif()
if(NOT DEFINED CMAKE_INSTALL_RPATH)
    set(CMAKE_INSTALL_RPATH "$ORIGIN;$ORIGIN/../binder")
endif()
set(BUILD_SHARED_LIBS ON)
set(CMAKE_CXX_FLAGS_INIT "-Wno-write-strings -Wno-attributes -Wno-return-type")

function(_stage_module_headers)
    get_property(_targets DIRECTORY PROPERTY BUILDSYSTEM_TARGETS)
    foreach(_target IN LISTS _targets)
        if(_target MATCHES "^(.+)-v(.+)-cpp$")
            install(
                DIRECTORY "${PROJECT_SOURCE_DIR}/${CMAKE_MATCH_1}/${CMAKE_MATCH_2}/include/"
                DESTINATION "${PROJECT_SOURCE_DIR}/out/build/include/${CMAKE_MATCH_1}/${CMAKE_MATCH_2}/include"
                FILES_MATCHING PATTERN "*.h"
            )
        endif()
    endforeach()
endfunction()

cmake_language(DEFER CALL _stage_module_headers)
