cmake_minimum_required(VERSION 3.24)
project(HertzDrive VERSION 0.1.0 LANGUAGES CXX)
if(NOT WIN32)
  message(FATAL_ERROR "HertzDrive currently targets Windows only.")
endif()
add_executable(hertzdrive-analyzer
  src/analyzer/main.cpp
  src/analyzer/storage_inventory.cpp
  src/analyzer/pnp_topology.cpp
)
target_compile_features(hertzdrive-analyzer PRIVATE cxx_std_20)
target_compile_definitions(hertzdrive-analyzer PRIVATE UNICODE _UNICODE WIN32_LEAN_AND_MEAN NOMINMAX)
target_link_libraries(hertzdrive-analyzer PRIVATE setupapi cfgmgr32)
if(MSVC)
  target_compile_options(hertzdrive-analyzer PRIVATE /W4 /permissive- /EHsc)
endif()
