cmake_minimum_required(VERSION 3.16)
project(ror_formation_layout LANGUAGES CXX)

add_executable(formation_layout_smoke formation_layout_smoke.cpp formation_layout.cpp)
target_compile_features(formation_layout_smoke PRIVATE cxx_std_17)

enable_testing()
add_test(NAME formation_layout COMMAND formation_layout_smoke)
