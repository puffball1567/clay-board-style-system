#!/bin/sh
# Stage the pinned binding privately. Never patch an installed Nimble package.
set -eu
src=${1:?Pass the joltnim 0.2.0 src directory}
mkdir -p nimcache
expected=c238ac413ebb13c06863f4aa480fd1522725b13d5bf96831775579ba8212670f
if [ "$(sha256sum "$src/jolt.nim" | cut -d' ' -f1)" != "$expected" ]; then
  echo "Expected the unmodified joltnim 0.2.0 sources" >&2
  exit 1
fi
dest=$(mktemp -d nimcache/joltnim-0.2.0.XXXXXXXX)
cp -R "$src/jolt" "$src/jolt.nim" "$dest/"
patch --silent --batch --fuzz=0 -d "$dest" -p1 < "$(dirname "$0")/joltnim-0.2.0.patch"
echo "$PWD/$dest"
