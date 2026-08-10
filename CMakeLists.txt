########################################################################
# Project setup
########################################################################
cmake_minimum_required(VERSION 3.16)
project(gr-htra_device VERSION 1.0.0 LANGUAGES C CXX)
enable_testing()

if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release CACHE STRING "Build type" FORCE)
endif()

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)

if((CMAKE_CXX_COMPILER_ID MATCHES "Clang" OR
    CMAKE_CXX_COMPILER_ID STREQUAL "GNU") AND NOT WIN32)
    add_compile_options(-fvisibility=hidden)
endif()

########################################################################
# GNU Radio dependencies
########################################################################
find_package(Gnuradio "3.9" REQUIRED)
include(GrVersion)
include(GrPlatform)

if(NOT CMAKE_MODULES_DIR)
    set(CMAKE_MODULES_DIR lib${LIB_SUFFIX}/cmake)
endif()

########################################################################
# HTRA API dependency
#
# Selection policy:
#   1. Use HTRAAPI_LIBRARY when explicitly supplied by install.sh/user.
#   2. Otherwise prefer an already-installed local system library.
#   3. Only if no local library is found, use htraapi/lib/<architecture>/.
########################################################################
set(HTRAAPI_BUNDLED_INCLUDE_DIR "${CMAKE_SOURCE_DIR}/htraapi/include")

string(TOLOWER "${CMAKE_SYSTEM_PROCESSOR}" HTRA_PROCESSOR_LOWER)
if(HTRA_PROCESSOR_LOWER MATCHES "^(aarch64|arm64)$")
    set(HTRAAPI_ARCH_KEY "aarch64")
    set(HTRAAPI_ARCH_REGEX "ARM aarch64")
elseif(HTRA_PROCESSOR_LOWER MATCHES "^(armv7l|armv7|armhf)$")
    set(HTRAAPI_ARCH_KEY "armv7")
    set(HTRAAPI_ARCH_REGEX "ELF 32-bit.*ARM")
elseif(HTRA_PROCESSOR_LOWER MATCHES "^(x86_64|amd64)$")
    set(HTRAAPI_ARCH_KEY "x86_64")
    set(HTRAAPI_ARCH_REGEX "x86-64")
else()
    message(FATAL_ERROR
        "Unsupported architecture '${CMAKE_SYSTEM_PROCESSOR}'. "
        "Supported: aarch64/arm64, armv7/armv7l/armhf, x86_64/amd64."
    )
endif()
set(HTRAAPI_BUNDLED_LIBRARY_DIR "${CMAKE_SOURCE_DIR}/htraapi/lib/${HTRAAPI_ARCH_KEY}")

if(NOT HTRAAPI_INCLUDE_DIR)
    find_path(HTRAAPI_INCLUDE_DIR
        NAMES htra_api.h
        HINTS
            /usr/local/include
            /usr/include
            "${HTRAAPI_BUNDLED_INCLUDE_DIR}"
        REQUIRED
    )
endif()

# Prefer local system libraries. Do not include the bundled directory here.
if(NOT HTRAAPI_LIBRARY)
    find_library(HTRAAPI_LOCAL_LIBRARY
        NAMES htraapi libhtraapi
        HINTS
            /usr/local/lib
            /usr/lib
            /lib
            /usr/lib/${CMAKE_LIBRARY_ARCHITECTURE}
            /lib/${CMAKE_LIBRARY_ARCHITECTURE}
    )
    if(HTRAAPI_LOCAL_LIBRARY)
        set(HTRAAPI_LIBRARY "${HTRAAPI_LOCAL_LIBRARY}")
        message(STATUS "HTRA API source: local system library")
    endif()
endif()

# A device image may contain only a versioned libhtraapi.so.0.x.y. Look for
# those local files before considering the bundled copy.
if(NOT HTRAAPI_LIBRARY)
    file(GLOB HTRAAPI_VERSIONED_LOCAL_CANDIDATES
        "/usr/local/lib/libhtraapi.so.*"
        "/usr/lib/libhtraapi.so.*"
        "/lib/libhtraapi.so.*"
        "/usr/lib/${CMAKE_LIBRARY_ARCHITECTURE}/libhtraapi.so.*"
        "/lib/${CMAKE_LIBRARY_ARCHITECTURE}/libhtraapi.so.*"
    )
    if(HTRAAPI_VERSIONED_LOCAL_CANDIDATES)
        list(SORT HTRAAPI_VERSIONED_LOCAL_CANDIDATES)
        list(REVERSE HTRAAPI_VERSIONED_LOCAL_CANDIDATES)
        list(GET HTRAAPI_VERSIONED_LOCAL_CANDIDATES 0 HTRAAPI_LIBRARY)
        message(STATUS "HTRA API source: local versioned library")
    endif()
endif()

# Final fallback: the package copy for the current architecture.
if(NOT HTRAAPI_LIBRARY)
    file(GLOB HTRAAPI_BUNDLED_CANDIDATES
        "${HTRAAPI_BUNDLED_LIBRARY_DIR}/libhtraapi.so.*"
    )
    if(HTRAAPI_BUNDLED_CANDIDATES)
        list(SORT HTRAAPI_BUNDLED_CANDIDATES)
        list(REVERSE HTRAAPI_BUNDLED_CANDIDATES)
        list(GET HTRAAPI_BUNDLED_CANDIDATES 0 HTRAAPI_LIBRARY)
        message(WARNING
            "No local libhtraapi was found. CMake is using the bundled library: "
            "${HTRAAPI_LIBRARY}. Running ./install.sh is recommended because it "
            "installs the complete bundled runtime dependency set first."
        )
    endif()
endif()

if(NOT HTRAAPI_LIBRARY)
    message(FATAL_ERROR
        "No libhtraapi was found locally and no bundled library exists in "
        "${HTRAAPI_BUNDLED_LIBRARY_DIR}."
    )
endif()

get_filename_component(HTRAAPI_LIBRARY_REAL "${HTRAAPI_LIBRARY}" REALPATH)
message(STATUS "HTRA API header:  ${HTRAAPI_INCLUDE_DIR}/htra_api.h")
message(STATUS "HTRA API library: ${HTRAAPI_LIBRARY_REAL}")

find_program(FILE_EXECUTABLE file REQUIRED)
execute_process(
    COMMAND "${FILE_EXECUTABLE}" -L "${HTRAAPI_LIBRARY_REAL}"
    OUTPUT_VARIABLE HTRAAPI_FILE_INFO
    ERROR_VARIABLE HTRAAPI_FILE_ERROR
    RESULT_VARIABLE HTRAAPI_FILE_RESULT
    OUTPUT_STRIP_TRAILING_WHITESPACE
)
if(NOT HTRAAPI_FILE_RESULT EQUAL 0)
    message(FATAL_ERROR "Unable to inspect ${HTRAAPI_LIBRARY_REAL}: ${HTRAAPI_FILE_ERROR}")
endif()
if(NOT HTRAAPI_FILE_INFO MATCHES "${HTRAAPI_ARCH_REGEX}")
    message(FATAL_ERROR
        "Incompatible HTRA API library for ${CMAKE_SYSTEM_PROCESSOR}:\n"
        "  ${HTRAAPI_LIBRARY_REAL}\n"
        "  ${HTRAAPI_FILE_INFO}"
    )
endif()

add_library(HTRAAPI::htraapi UNKNOWN IMPORTED GLOBAL)
set_target_properties(HTRAAPI::htraapi PROPERTIES
    IMPORTED_LOCATION "${HTRAAPI_LIBRARY_REAL}"
    INTERFACE_INCLUDE_DIRECTORIES "${HTRAAPI_INCLUDE_DIR}"
)

########################################################################
# Module subdirectories
########################################################################
add_subdirectory(include/htra_device)
add_subdirectory(lib)

if(ENABLE_PYTHON)
    message(STATUS "Python bindings and GRC components are enabled")
    add_subdirectory(grc)
    add_subdirectory(bindings)
else()
    message(STATUS "Python bindings and GRC components are disabled")
endif()
