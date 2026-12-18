#!/bin/sh
set -eu
dir=$(sh tools/audio/prepare.sh "${CBSS_MINIAUDIO_DIR:-nimcache/miniaudio-0.11.26}")
for model in arc orc; do
  nim c --mm:"$model" --path:src -d:useMalloc -d:cbssMiniaudioDir="$dir" \
    --nimcache:"nimcache/audio-$model-cache" --out:"nimcache/test-audio-$model" \
    tests/audio/test_audio.nim
  valgrind --vgdb=no --leak-check=full --error-exitcode=99 "nimcache/test-audio-$model"
done
