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
# HTRA API dependency: only the project-managed SDK, never a system SDK.
########################################################################
set(HTRAAPI_INSTALL_ROOT "/opt/gr-htra")
set(HTRAAPI_BUILD_ROOT "${HTRAAPI_INSTALL_ROOT}" CACHE PATH
    "Private HTRA SDK staging directory prepared by install.sh")
set(HTRAAPI_INCLUDE_DIR "${HTRAAPI_BUILD_ROOT}/include")
set(HTRAAPI_LIBRARY_DIR "${HTRAAPI_BUILD_ROOT}/lib")
set(HTRAAPI_LIBRARY "${HTRAAPI_LIBRARY_DIR}/libhtraapi.so")

if(NOT EXISTS "${HTRAAPI_BUILD_ROOT}/.gr-htra-sdk-owner" OR
   NOT EXISTS "${HTRAAPI_INCLUDE_DIR}/htra_api.h" OR
   NOT EXISTS "${HTRAAPI_LIBRARY}")
    message(FATAL_ERROR "Private HTRA SDK is missing. Run ./install.sh first.")
endif()
file(READ "${HTRAAPI_BUILD_ROOT}/.gr-htra-sdk-owner" HTRAAPI_OWNER)
string(STRIP "${HTRAAPI_OWNER}" HTRAAPI_OWNER)
if(NOT HTRAAPI_OWNER STREQUAL "gr-htra-receiver-sdk-v1")
    message(FATAL_ERROR "Invalid private HTRA SDK ownership marker.")
endif()
get_filename_component(HTRAAPI_LIBRARY_REAL "${HTRAAPI_LIBRARY}" REALPATH)
get_filename_component(HTRAAPI_LIBDIR_REAL "${HTRAAPI_LIBRARY_DIR}" REALPATH)
get_filename_component(HTRAAPI_REAL_PARENT "${HTRAAPI_LIBRARY_REAL}" DIRECTORY)
if(NOT HTRAAPI_REAL_PARENT STREQUAL HTRAAPI_LIBDIR_REAL)
    message(FATAL_ERROR "The HTRA API symlink points outside the private SDK.")
endif()
string(TOLOWER "${CMAKE_SYSTEM_PROCESSOR}" HTRA_PROCESSOR_LOWER)
if(HTRA_PROCESSOR_LOWER MATCHES "^(aarch64|arm64)$")
    set(HTRAAPI_ARCH_REGEX "ARM aarch64")
elseif(HTRA_PROCESSOR_LOWER MATCHES "^(armv7l|armv7|armhf)$")
    set(HTRAAPI_ARCH_REGEX "ELF 32-bit.*ARM")
elseif(HTRA_PROCESSOR_LOWER MATCHES "^(x86_64|amd64)$")
    set(HTRAAPI_ARCH_REGEX "x86-64")
else()
    message(FATAL_ERROR "Unsupported architecture: ${CMAKE_SYSTEM_PROCESSOR}")
endif()
find_program(FILE_EXECUTABLE file REQUIRED)
execute_process(COMMAND "${FILE_EXECUTABLE}" -L "${HTRAAPI_LIBRARY_REAL}"
    OUTPUT_VARIABLE HTRAAPI_FILE_INFO RESULT_VARIABLE HTRAAPI_FILE_RESULT)
if(NOT HTRAAPI_FILE_RESULT EQUAL 0 OR NOT HTRAAPI_FILE_INFO MATCHES "${HTRAAPI_ARCH_REGEX}")
    message(FATAL_ERROR "Incompatible HTRA API library: ${HTRAAPI_FILE_INFO}")
endif()
message(STATUS "HTRA API header:  ${HTRAAPI_INCLUDE_DIR}/htra_api.h")
message(STATUS "HTRA API library: ${HTRAAPI_LIBRARY_REAL}")
message(STATUS "HTRA API runtime: ${HTRAAPI_INSTALL_ROOT}/lib")
add_library(HTRAAPI::htraapi SHARED IMPORTED GLOBAL)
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
