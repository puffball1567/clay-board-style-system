#!/bin/sh
# The optional audio build uses only the pinned upstream header.
set -eu
dir=${1:-nimcache/miniaudio-0.11.26}
digest=6b376c7fbb1352ba1e0e432ab66069b335ea9405e45cb6c30b97ef0f3c9c3e0e
mkdir -p "$dir"
cd "$dir"
if ! printf '%s  miniaudio.h\n' "$digest" | sha256sum -c --status - 2>/dev/null; then
  tmp=$(mktemp ./miniaudio.XXXXXX)
  trap 'rm -f "$tmp"' EXIT
  curl --fail --show-error --silent --location --retry 3 \
    https://raw.githubusercontent.com/mackron/miniaudio/0.11.26/miniaudio.h -o "$tmp"
  printf '%s  %s\n' "$digest" "$tmp" | sha256sum -c --status -
  mv "$tmp" miniaudio.h
fi
pwd
