#!/bin/sh
# SPDX-License-Identifier: Apache-2.0

set -eu

if [ "$#" -lt 4 ] || [ "$#" -gt 5 ]; then
  echo "usage: $0 <bgfxim-dir> <bgfx-dir> <bx-dir> <bimg-dir> [host|showcase|studio]" >&2
  exit 2
fi

bgfxim_dir=$1
bgfx_dir=$2
bx_dir=$3
bimg_dir=$4
demo_kind=${5:-host}

for required in \
  "$bgfxim_dir/bgfx.nim" \
  "$bgfx_dir/src/amalgamated.cpp" \
  "$bx_dir/src/amalgamated.cpp" \
  "$bimg_dir/src/image.cpp" \
  "$bimg_dir/3rdparty/astc-encoder/include/astcenc.h"
do
  test -f "$required" || {
    echo "missing bgfx demo input: $required" >&2
    exit 2
  }
done

case "$demo_kind" in
  host)
    for required in \
      "$bgfx_dir/examples/runtime/shaders/glsl/vs_cubes.bin" \
      "$bgfx_dir/examples/runtime/shaders/glsl/fs_cubes.bin"
    do
      test -f "$required" || {
        echo "missing bgfx demo input: $required" >&2
        exit 2
      }
    done
    ;;
  showcase|studio)
    test -n "${CBSS_SHADERC:-}" && test -x "$CBSS_SHADERC" || {
      echo "CBSS_SHADERC must point to the official bgfx shaderc executable" >&2
      exit 2
    }
    ;;
  *)
    echo "unknown bgfx demo kind: $demo_kind" >&2
    exit 2
    ;;
esac

if [ "$demo_kind" != studio ] && ! pkg-config --exists sdl3; then
  echo "SDL3 development files were not found through pkg-config" >&2
  exit 2
fi

build_dir=$(mktemp -d "${TMPDIR:-/tmp}/cbss-bgfx-demo.XXXXXX")
trap 'rm -rf -- "$build_dir"' EXIT HUP INT TERM

cxx=${CXX:-c++}
archiver=${AR:-ar}
simd_flag=
case $(uname -m) in
  x86_64|amd64) simd_flag=-msse4.1 ;;
esac
if [ "$demo_kind" = studio ]; then
  cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml
  cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml
  export LD_LIBRARY_PATH="$PWD/native/cosmic_text_bridge/target/release:$PWD/native/image_bridge/target/release${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
  export SDL_RENDER_DRIVER=opengl SDL_VIDEO_FORCE_EGL=1
  export CBSS_BGFX_SHADER_INCLUDE="$bgfx_dir/src"
  set -- -d:cbssSdl3LinkMode=bundled "-d:cbssRuntimeRoot=$PWD/vendor/sdl3"
else
  set -- -d:cbssSdl3LinkMode=system "--passC:$(pkg-config --cflags sdl3)" "--passL:$(pkg-config --libs sdl3)"
fi

echo "Building the optional CBSS bgfx OpenGL demo..."

"$cxx" -std=c++20 -O2 -fPIC -pthread $simd_flag \
  -DBX_CONFIG_DEBUG=0 \
  -I"$bx_dir/include" -I"$bx_dir/3rdparty" \
  -c "$bx_dir/src/amalgamated.cpp" -o "$build_dir/bx.o"

"$cxx" -std=c++20 -O2 -fPIC -pthread $simd_flag \
  -DBX_CONFIG_DEBUG=0 -DBGFX_CONFIG_RENDERER_OPENGL=43 \
  -I"$bgfx_dir/include" -I"$bgfx_dir/src" -I"$bgfx_dir/3rdparty" \
  -I"$bgfx_dir/3rdparty/khronos" \
  -I"$bx_dir/include" -I"$bx_dir/3rdparty" -I"$bimg_dir/include" \
  -c "$bgfx_dir/src/amalgamated.cpp" -o "$build_dir/bgfx.o"

"$cxx" -std=c++20 -O2 -fPIC -pthread $simd_flag \
  -DBX_CONFIG_DEBUG=0 -DASTCENC_F16C=0 -DASTCENC_NEON=0 \
  -I"$bimg_dir/include" -I"$bimg_dir/3rdparty/astc-encoder/include" \
  -I"$bx_dir/include" -I"$bx_dir/3rdparty" \
  -c "$bimg_dir/src/image.cpp" -o "$build_dir/bimg.o"

for source in "$bimg_dir"/3rdparty/astc-encoder/source/*.cpp; do
  name=${source##*/}
  "$cxx" -std=c++20 -O2 -fPIC -pthread $simd_flag \
    -DASTCENC_F16C=0 -DASTCENC_NEON=0 \
    -I"$bimg_dir/3rdparty/astc-encoder/include" \
    -I"$bimg_dir/3rdparty/astc-encoder/source" \
    -c "$source" -o "$build_dir/${name%.cpp}.o"
done
"$archiver" rcs "$build_dir/libbimg.a" "$build_dir/bimg.o" \
  "$build_dir"/astcenc_*.o

demo_source=examples/bgfx_host_demo.nim
shader_dir="$bgfx_dir/examples/runtime/shaders/glsl"
if [ "$demo_kind" = showcase ]; then
  shader_source=examples/shaders/v07_gpu_showcase
  shader_dir="$build_dir/showcase-shaders"
  mkdir -p "$shader_dir"
  "$CBSS_SHADERC" \
    -f "$shader_source/vs_showcase.sc" \
    -o "$shader_dir/vs_showcase.bin" \
    --platform linux --type vertex --profile 330 --Werror \
    --varyingdef "$shader_source/varying.def.sc" \
    -i "$bgfx_dir/src"
  "$CBSS_SHADERC" \
    -f "$shader_source/fs_showcase.sc" \
    -o "$shader_dir/fs_showcase.bin" \
    --platform linux --type fragment --profile 330 --Werror \
    --varyingdef "$shader_source/varying.def.sc" \
    -i "$bgfx_dir/src"
  demo_source=examples/v07_gpu_showcase_demo.nim
elif [ "$demo_kind" = studio ]; then
  demo_source=examples/v08_studio_demo.nim
fi

nim c -r --mm:arc -d:release -d:cbssGpuBgfx \
  "$@" --path:src --path:"$bgfxim_dir" \
  --nimcache:"$build_dir/nim" --out:"$build_dir/cbss-bgfx-host-demo" \
  --passC:"-I$bgfx_dir/include" --passC:"-I$bx_dir/include" \
  --passL:"$build_dir/bgfx.o" --passL:"$build_dir/libbimg.a" \
  --passL:"$build_dir/bx.o" --passL:-lstdc++ --passL:-pthread \
  --passL:-ldl --passL:-lm \
  "$demo_source" \
  "$shader_dir"
