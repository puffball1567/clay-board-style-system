#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

if command -v unzip >/dev/null 2>&1; then
  exit 0
fi

windows_tar="$(cygpath -u -S)/tar.exe"
test -x "$windows_tar"
shim_dir="$(mktemp -d "$(cygpath -u "$RUNNER_TEMP")/cbss-nim-unzip.XXXXXX")"

# The pinned Nim installer invokes unzip as `unzip -q nim.zip`.
cat > "$shim_dir/unzip" <<'SH'
#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 2 || $1 != -q ]]; then
  printf '%s\n' 'Usage: unzip -q <archive.zip>' >&2
  exit 2
fi
exec "$(cygpath -u -S)/tar.exe" -xf "$2"
SH

chmod +x "$shim_dir/unzip"
cygpath -w "$shim_dir" >> "$GITHUB_PATH"
