cmake_minimum_required(VERSION 3.16)
project(lumora_jni LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

set(LUMORA_BUILD_TESTS OFF CACHE BOOL "" FORCE)
add_subdirectory(
  "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../engine"
  "${CMAKE_CURRENT_BINARY_DIR}/lumora_engine"
)

add_library(lumora_jni SHARED lumora_jni.cpp)

find_library(LOG_LIB log)

target_link_libraries(lumora_jni PRIVATE
  lumora_engine
  ${LOG_LIB}
)
