cmake_minimum_required(VERSION 3.16)
project(ghost_media_engine LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

add_library(ghost_media_engine STATIC
  src/media_engine.cpp
)
target_include_directories(ghost_media_engine PUBLIC include)

add_executable(ghost_media_cli src/cli_main.cpp)
target_link_libraries(ghost_media_cli PRIVATE ghost_media_engine)
