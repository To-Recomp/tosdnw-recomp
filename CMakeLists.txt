cmake_minimum_required(VERSION 3.20)
project(tosdnw_recomp LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE Release)
endif()

# gcrecomp (the To-Recomp fork) provides the runtime libraries.
set(GCRECOMP_DIR "${CMAKE_SOURCE_DIR}/../gcrecomp" CACHE PATH "Path to the gcrecomp checkout")
set(GCRECOMP_BUILD_TOOLS OFF CACHE BOOL "" FORCE)
set(GCRECOMP_BUILD_EXAMPLE OFF CACHE BOOL "" FORCE)
add_subdirectory(${GCRECOMP_DIR} gcrecomp EXCLUDE_FROM_ALL)

# Code generated from the player's own main.dol (never committed): scripts/regen.sh, one folder per game id.
set(RELEASE "rt4eaf" CACHE STRING "Game id (lower case) of the generated code to build")
set(GENERATED_DIR "${CMAKE_SOURCE_DIR}/generated/${RELEASE}" CACHE PATH "Output of gcrecomp_recompiler")
file(GLOB GENERATED_SOURCES CONFIGURE_DEPENDS "${GENERATED_DIR}/*.cpp")
if(NOT GENERATED_SOURCES)
  message(FATAL_ERROR "No generated sources in ${GENERATED_DIR}. Run scripts/regen.sh first.")
endif()

add_executable(tosdnw_boot src/main.cpp ${GENERATED_SOURCES})
target_include_directories(tosdnw_boot PRIVATE ${GENERATED_DIR})
target_compile_options(tosdnw_boot PRIVATE -O1 -w)
target_link_libraries(tosdnw_boot PRIVATE gcrecomp_gp gcrecomp_runtime gcrecomp_gx gcrecomp_audio gcrecomp_input)
if(WIN32)
  # What the libraries and the static SDL3 need from Windows, then a 512 MB main-thread stack (the generated code
  # recurses deeply, as `ulimit -s unlimited` allows on Linux). Same line as tos-recomp's toolkit.
  target_link_libraries(tosdnw_boot PRIVATE m kernel32 user32 gdi32 winmm imm32 ole32 oleaut32 version uuid advapi32
    setupapi shell32 dinput8 xinput1_4)
  target_link_options(tosdnw_boot PRIVATE -Wl,--stack,536870912)
else()
  target_link_libraries(tosdnw_boot PRIVATE pthread)
endif()
