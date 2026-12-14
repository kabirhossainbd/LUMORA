cmake_minimum_required(VERSION 3.16)
project(lumora_engine VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# Only enable tests by default when built standalone (e.g. host CI),
# not when embedded via add_subdirectory in Android NDK / iOS builds.
if(CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR)
  set(LUMORA_IS_TOP_LEVEL ON)
else()
  set(LUMORA_IS_TOP_LEVEL OFF)
endif()

option(LUMORA_BUILD_TESTS "Build lumora_engine unit tests" ${LUMORA_IS_TOP_LEVEL})
option(LUMORA_BUILD_SHARED "Build lumora_engine as a shared library" OFF)

set(LUMORA_ENGINE_SOURCES
  src/color_science/color_science.cpp
  src/lut/cube_lut.cpp
  src/enhance/image_processor.cpp
  src/c_api.cpp
)

if(LUMORA_BUILD_SHARED)
  add_library(lumora_engine SHARED ${LUMORA_ENGINE_SOURCES})
else()
  add_library(lumora_engine STATIC ${LUMORA_ENGINE_SOURCES})
endif()

set_target_properties(lumora_engine PROPERTIES
  POSITION_INDEPENDENT_CODE ON
  CXX_VISIBILITY_PRESET default
)

target_include_directories(lumora_engine
  PUBLIC
    $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>
)

target_compile_options(lumora_engine PRIVATE
  $<$<CXX_COMPILER_ID:Clang,AppleClang,GNU>:-Wall -Wextra -Wpedantic>
)

if(LUMORA_BUILD_TESTS)
  enable_testing()
  add_executable(lumora_engine_tests tests/test_main.cpp)
  target_link_libraries(lumora_engine_tests PRIVATE lumora_engine)
  target_compile_options(lumora_engine_tests PRIVATE
    $<$<CXX_COMPILER_ID:Clang,AppleClang,GNU>:-Wall -Wextra -Wpedantic>
  )
  add_test(NAME lumora_engine_unit_tests COMMAND lumora_engine_tests)
endif()
