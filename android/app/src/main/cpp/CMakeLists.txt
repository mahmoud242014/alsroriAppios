cmake_minimum_required(VERSION 3.10)
project(frame_probe LANGUAGES CXX)

# A writable video frame hook for the Agora engine. The Flutter plugin exposes raw frames to Dart
# read-only, so the frame has to be reached from here, natively, where it can be modified before
# the SDK encodes it. The Agora headers are the ones that ship with the plugin's own SDK build, so
# the interface layout matches the library that is actually loaded at runtime.

add_library(frame_probe SHARED frame_probe.cpp)

target_include_directories(frame_probe PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/agora_include)

set_target_properties(frame_probe PROPERTIES CXX_STANDARD 17 CXX_STANDARD_REQUIRED ON)

find_library(log-lib log)
target_link_libraries(frame_probe ${log-lib})
