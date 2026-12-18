#!/bin/sh
# Run from the project root on Linux with the optional dependencies in docs/physics.md.
set -eu
: "${CBSS_BOX2D_SRC:?Set CBSS_BOX2D_SRC to the box2d.nim src directory}"
test -f "$CBSS_BOX2D_SRC/box2d.nim"
mkdir -p nimcache
work=$(mktemp -d nimcache/physics.XXXXXXXX)
trap 'rm -rf "$work"' EXIT

echo "Checking the default GUI binary"
nim c -r --hints:off --path:src --nimcache:"$work/gui" --out:"$work/probe" tests/physics/gui_only.nim
nm -C "$work/probe" > "$work/symbols"
readelf -d "$work/probe" >> "$work/symbols"
if grep -Ei 'ma_engine_init|cbss_mixer_open|audio_bridge.c|b2CreateWorld|JPH::|libJolt|libbox2d|box2d\.nim|/physics(2d|3d|_layers|_debug(2d|3d)?)?\.nim' \
    "$work/symbols" "$work/gui/"*.json; then
  echo "Unexpected audio or physics dependency in the default GUI build" >&2
  exit 1
fi

check_memory() {
  valgrind --vgdb=no --leak-check=full --errors-for-leak-kinds=definite,indirect,possible \
    --error-exitcode=99 "$1"
}

check_jolt() {
  echo "Checking Jolt ($1, $mm)"
  sh tools/physics/jolt_cpp.sh -d:useMalloc --hints:off --mm:"$mm" --path:src \
    --nimcache:"$work/$1-$mm" --out:"$work/jolt" tests/physics/test_jolt.nim
  check_memory "$work/jolt"
}

for mm in arc orc; do
  echo "Checking Box2D ($mm)"
  nim c -d:useMalloc --hints:off --mm:"$mm" --path:src --path:"$CBSS_BOX2D_SRC" \
    --nimcache:"$work/box-$mm" --out:"$work/box" tests/physics/test_box2d.nim
  check_memory "$work/box"
  check_jolt jolt
  if [ -n "${CBSS_JOLT_DEBUG_LIB:-}" ]; then
    CBSS_JOLT_LIB="$CBSS_JOLT_DEBUG_LIB" CBSS_JOLT_DEBUG_RENDERER=1 check_jolt jolt-debug
  fi
done
echo "Checking the SDL3 demo"
cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml
SDL_VIDEODRIVER=dummy SDL_RENDER_DRIVER=software CBSS_PHYSICS_SMOKE=1 \
  nim c -r -d:release --hints:off --mm:arc --path:src --path:"$CBSS_BOX2D_SRC" \
    -d:cbssSdl3LinkMode=bundled -d:cbssRuntimeRoot="$PWD/vendor/sdl3" \
    --nimcache:"$work/demo" --out:"$work/boxes" examples/physics_boxes.nim
