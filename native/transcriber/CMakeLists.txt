cmake_minimum_required(VERSION 3.15)
project(nullpeer_transcriber C CXX)

if(NOT WHISPER_SRC)
  message(FATAL_ERROR "Set -DWHISPER_SRC=<whisper.cpp folder>")
endif()

get_filename_component(WHISPER_REAL "${WHISPER_SRC}" REALPATH)
add_compile_options(
  "-ffile-prefix-map=${WHISPER_REAL}=whisper.cpp"
  "-ffile-prefix-map=${WHISPER_SRC}=whisper.cpp"
  "-ffile-prefix-map=${CMAKE_CURRENT_SOURCE_DIR}=transcriber"
  "-ffile-prefix-map=${CMAKE_BINARY_DIR}=build"
)
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(WHISPER_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(WHISPER_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(WHISPER_BUILD_SERVER OFF CACHE BOOL "" FORCE)
set(GGML_OPENMP OFF CACHE BOOL "" FORCE)
set(GGML_NATIVE OFF CACHE BOOL "" FORCE)
add_subdirectory(${WHISPER_SRC} whisper_build)

add_library(nullpeer_transcriber SHARED transcriber.c)
target_include_directories(nullpeer_transcriber PRIVATE ${WHISPER_SRC}/include ${WHISPER_SRC}/ggml/include)
target_link_libraries(nullpeer_transcriber PRIVATE whisper)
