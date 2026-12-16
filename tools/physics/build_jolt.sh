#!/bin/sh
# Keep these settings in sync with jolt_cpp.sh.
set -eu
: "${CBSS_JOLT_ROOT:?Set CBSS_JOLT_ROOT to the Jolt Physics source root}"
build=${1:-nimcache/jolt-build}
debug_renderer=OFF
if [ "${CBSS_JOLT_DEBUG_RENDERER:-0}" = 1 ]; then debug_renderer=ON; fi
cmake -S "$CBSS_JOLT_ROOT/Build" -B "$build" -G Ninja \
  -DCMAKE_BUILD_TYPE=Distribution -DCMAKE_CXX_COMPILER=g++ \
  -DDEBUG_RENDERER_IN_DISTRIBUTION="$debug_renderer" \
  -DTARGET_UNIT_TESTS=OFF -DTARGET_HELLO_WORLD=OFF \
  -DTARGET_PERFORMANCE_TEST=OFF -DTARGET_SAMPLES=OFF -DTARGET_VIEWER=OFF \
  -DJPH_USE_DX12=OFF -DJPH_USE_VK=OFF -DJPH_USE_MTL=OFF \
  -DJPH_USE_CPU_COMPUTE=ON -DINTERPROCEDURAL_OPTIMIZATION=OFF \
  -DENABLE_ALL_WARNINGS=OFF
cmake --build "$build" --target Jolt --parallel 2
