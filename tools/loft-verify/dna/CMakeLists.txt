cmake_minimum_required(VERSION 3.16)
project(LoftDNA LANGUAGES CXX)
set(RL_BUILD_TESTS OFF CACHE BOOL "")
set(RL_BUILD_BENCHMARKS OFF CACHE BOOL "")
set(RL_BUILD_EXAMPLES OFF CACHE BOOL "")
add_subdirectory("${SDK}" riglogic EXCLUDE_FROM_ALL)

add_executable(loft-dna main.cpp)
add_executable(synthetic fixture.cpp
    "${SDK}/tests/rltests/dna/FakeReader.cpp"
    "${SDK}/tests/rltests/dna/SyntheticFullReader.cpp")
target_include_directories(synthetic PRIVATE "${SDK}/tests")
foreach(target loft-dna synthetic)
    target_compile_features(${target} PRIVATE cxx_std_17)
    target_link_libraries(${target} PRIVATE RigLogic::riglogic4)
endforeach()
