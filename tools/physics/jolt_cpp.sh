#!/bin/sh
# Compile against Jolt 5.6.0's Linux x86-64 Distribution CPU configuration.
set -eu
: "${CBSS_JOLT_NIM_SRC:?Set CBSS_JOLT_NIM_SRC to the joltnim src directory}"
: "${CBSS_JOLT_ROOT:?Set CBSS_JOLT_ROOT to the Jolt Physics source root}"
: "${CBSS_JOLT_LIB:?Set CBSS_JOLT_LIB to the matching static library}"
test -f "$CBSS_JOLT_NIM_SRC/jolt.nim"
test -f "$CBSS_JOLT_ROOT/Jolt/Jolt.h"
test -f "$CBSS_JOLT_LIB"
if [ "${CBSS_JOLT_DEBUG_RENDERER:-0}" = 1 ]; then
  set -- -d:joltDebugRenderer --passC:-fno-rtti "$@"
fi
exec nim cpp --path:"$CBSS_JOLT_NIM_SRC" --passC:"-I$CBSS_JOLT_ROOT" \
  --passC:"-std=c++17 -DNDEBUG -DJPH_OBJECT_STREAM -DJPH_USE_CPU_COMPUTE" \
  --passC:"-DJPH_USE_AVX -DJPH_USE_AVX2 -DJPH_USE_F16C -DJPH_USE_FMADD" \
  --passC:"-DJPH_USE_LZCNT -DJPH_USE_SSE4_1 -DJPH_USE_SSE4_2 -DJPH_USE_TZCNT" \
  --passC:"-mavx2 -mbmi -mpopcnt -mlzcnt -mf16c -mfma -mfpmath=sse -pthread" \
  --passL:"$CBSS_JOLT_LIB" --passL:-pthread "$@"
