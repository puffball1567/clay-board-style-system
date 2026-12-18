#!/bin/sh
# Only the resolved include directory goes to stdout. Callers pass it to -I.
set -eu
dir=${1:-nimcache/miniaudio-0.11.26}
digest=6b376c7fbb1352ba1e0e432ab66069b335ea9405e45cb6c30b97ef0f3c9c3e0e
mkdir -p "$dir"
cd "$dir"

verify_header() {
  printf '%s  %s\n' "$digest" "$1" | sha256sum --check --status - >&2
}

if [ ! -f miniaudio.h ] || ! verify_header miniaudio.h; then
  tmp=$(mktemp ./miniaudio.XXXXXX)
  trap 'rm -f "$tmp"' EXIT
  curl --fail --show-error --silent --location --retry 3 \
    https://raw.githubusercontent.com/mackron/miniaudio/0.11.26/miniaudio.h -o "$tmp"
  if ! verify_header "$tmp"; then
    echo "miniaudio 0.11.26 header checksum mismatch" >&2
    exit 1
  fi
  mv "$tmp" miniaudio.h
fi
pwd
