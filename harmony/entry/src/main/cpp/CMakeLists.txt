# HarmonyOS native build for libink.so (MathNote shared ink core).
# The shared core is compiled directly from the repository's android/core
# directory; it is never copied or forked into harmony/.

cmake_minimum_required(VERSION 3.5.0)
project(mathnote_ink)

set(NATIVERENDER_ROOT_PATH ${CMAKE_CURRENT_SOURCE_DIR})

if(DEFINED PACKAGE_FIND_FILE)
    include(${PACKAGE_FIND_FILE})
endif()

# harmony/entry/src/main/cpp -> repository root -> android/core
set(MATHNOTE_INK_CORE_DIR ${CMAKE_CURRENT_SOURCE_DIR}/../../../../../android/core)

add_library(ink SHARED
    ink_napi.cpp
    ${MATHNOTE_INK_CORE_DIR}/ink_core.cpp)

target_include_directories(ink PRIVATE
    ${NATIVERENDER_ROOT_PATH}
    ${MATHNOTE_INK_CORE_DIR})

target_compile_features(ink PRIVATE cxx_std_17)

target_link_libraries(ink PUBLIC libace_napi.z.so)
