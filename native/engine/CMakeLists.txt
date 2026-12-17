# FYP Bench native engine: llama.cpp (submodule, pinned 5e03bdd) + the fyp_* C API.
#
# The D3 build flags (GGML_*, LLAMA_OPENSSL, toolchain, ABI) are passed in by the build scripts
# (native/build_android.sh, native/build_ios.sh, native/build_host.sh); this file only adds what
# every platform needs to get llama.cpp's server-context library, and records the effective
# flags in fyp_engine_info().
#
# Targets:
#   fyp_engine  Android: SHARED (only fyp_* exported, llama/ggml/common/server-context static)
#               iOS and host: STATIC
#   engine_cli  host only: parity and reload tests on the Mac
cmake_minimum_required(VERSION 3.22)
project(fyp_engine C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
# llama.cpp only sets PIC when BUILD_SHARED_LIBS is on; static libs linked into a .so need it
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

set(LLAMA_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../llama.cpp" CACHE PATH "llama.cpp source (submodule)")

# llama.cpp as static libraries
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
# server-context lives in tools/server and needs common (jinja templates, sampler) and mtmd
set(LLAMA_BUILD_COMMON ON  CACHE BOOL "" FORCE)
set(LLAMA_BUILD_TOOLS  ON  CACHE BOOL "" FORCE)
set(LLAMA_BUILD_SERVER ON  CACHE BOOL "" FORCE)
set(LLAMA_BUILD_TESTS    OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_APP      OFF CACHE BOOL "" FORCE)
# the web UI is never built or downloaded (it belongs to llama-server-impl, which we do not link)
set(LLAMA_BUILD_UI        OFF CACHE BOOL "" FORCE)
set(LLAMA_USE_PREBUILT_UI OFF CACHE BOOL "" FORCE)

# EXCLUDE_FROM_ALL: only the targets fyp_engine / engine_cli depend on get built
add_subdirectory(${LLAMA_DIR} llama EXCLUDE_FROM_ALL)

# --- effective build flags, recorded in fyp_engine_info() ---------------------------------------
set(_fyp_flag_vars
    CMAKE_BUILD_TYPE CMAKE_SYSTEM_NAME CMAKE_OSX_ARCHITECTURES CMAKE_OSX_DEPLOYMENT_TARGET
    ANDROID_ABI ANDROID_PLATFORM ANDROID_STL ANDROID_NDK_REVISION
    BUILD_SHARED_LIBS GGML_NATIVE GGML_CPU_ARM_ARCH GGML_OPENMP GGML_OPENMP_ENABLED GGML_LLAMAFILE
    GGML_CPU_KLEIDIAI GGML_CPU_REPACK GGML_METAL GGML_METAL_EMBED_LIBRARY GGML_BLAS GGML_BLAS_VENDOR
    GGML_ACCELERATE LLAMA_OPENSSL LLAMA_SUBPROCESS)
set(FYP_BUILD_FLAGS "")
foreach(_v IN LISTS _fyp_flag_vars)
    if(DEFINED ${_v} AND NOT "${${_v}}" STREQUAL "")
        string(APPEND FYP_BUILD_FLAGS "${_v}=${${_v}} ")
    endif()
endforeach()
string(APPEND FYP_BUILD_FLAGS "CXX=${CMAKE_CXX_COMPILER_ID}-${CMAKE_CXX_COMPILER_VERSION}")
string(REPLACE "\"" "'" FYP_BUILD_FLAGS "${FYP_BUILD_FLAGS}")
configure_file(fyp_build_config.h.in ${CMAKE_CURRENT_BINARY_DIR}/gen/fyp_build_config.h @ONLY)
message(STATUS "fyp_engine build flags: ${FYP_BUILD_FLAGS}")

# --- fyp_engine -----------------------------------------------------------------------------------
if(ANDROID)
    add_library(fyp_engine SHARED fyp_engine.cpp)
    target_link_options(fyp_engine PRIVATE
        -Wl,--version-script=${CMAKE_CURRENT_SOURCE_DIR}/exports.map
        -Wl,--exclude-libs,ALL
        -Wl,-z,max-page-size=16384)
    set_target_properties(fyp_engine PROPERTIES LINK_DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/exports.map)
else()
    # iOS: libfyp_engine.a is force-loaded into Runner; host: linked into engine_cli
    add_library(fyp_engine STATIC fyp_engine.cpp)
endif()

target_include_directories(fyp_engine
    PUBLIC  ${CMAKE_CURRENT_SOURCE_DIR}
    PRIVATE ${LLAMA_DIR}/tools/server ${LLAMA_DIR}/tools/mtmd ${LLAMA_DIR}
            ${CMAKE_CURRENT_BINARY_DIR}/gen)
target_link_libraries(fyp_engine PRIVATE server-context vendor-hash)
if(ANDROID)
    # stdout/stderr -> logcat (__android_log_write), see install_platform_log_sink()
    target_link_libraries(fyp_engine PRIVATE log)
endif()
set_target_properties(fyp_engine PROPERTIES CXX_VISIBILITY_PRESET hidden VISIBILITY_INLINES_HIDDEN ON)

# --- engine_cli (host only) -----------------------------------------------------------------------
if(NOT ANDROID AND NOT CMAKE_SYSTEM_NAME STREQUAL "iOS")
    add_executable(engine_cli engine_cli.cpp)
    # engine calls go through the C API only; llama-common is used for JSON I/O
    target_link_libraries(engine_cli PRIVATE fyp_engine llama-common)
endif()
