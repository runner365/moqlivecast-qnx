#!/usr/bin/env bash
# Replace the vendored third-party libraries with versions that build on QNX 8.
#
# Why: the vendored libuv 1.44.3 targets the QNX 7.x syspage layout and fails to
# compile on QNX 8 (qtime_entry has no member nsec, syspage_entry has no member
# new_cpuinfo). The QNX 8 adaptation is PR #4801: not in 1.51.0, present from
# 1.52.0 onwards.
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"

LIBUV_VERSION="${LIBUV_VERSION:-1.53.0}"
DEST="$ROOT/upstream/3rdparty/libuv"

[ -d "$ROOT/upstream" ] || { echo "upstream/ is missing; run scripts/bootstrap.sh first" >&2; exit 1; }

minor_of() {
  sed -n 's/^#define UV_VERSION_MINOR[[:space:]]*\([0-9]*\).*/\1/p' "$1/include/uv/version.h" 2>/dev/null || echo 0
}

if [ -d "$DEST" ]; then
  cur=$(minor_of "$DEST")
  if [ "${cur:-0}" -ge 52 ]; then
    echo "==> libuv minor=$cur already satisfies QNX 8 (>=52), skipping"
    exit 0
  fi
  echo "==> libuv minor=$cur is too old, replacing with v$LIBUV_VERSION"
  mv "$DEST" "$DEST-$(minor_of "$DEST" >/dev/null 2>&1 && echo old || echo old)"
else
  echo "==> no vendored libuv, downloading v$LIBUV_VERSION"
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

URL="https://github.com/libuv/libuv/archive/refs/tags/v${LIBUV_VERSION}.tar.gz"
echo "==> downloading $URL"
curl -fL --retry 3 -o "$TMP/libuv.tar.gz" "$URL"
tar -xzf "$TMP/libuv.tar.gz" -C "$TMP"

SRC=$(find "$TMP" -maxdepth 1 -type d -name 'libuv-*' | head -1)
[ -n "$SRC" ] || { echo "no source directory after unpacking" >&2; exit 1; }

mv "$SRC" "$DEST"

echo "==> done: libuv $(sed -n 's/^#define UV_VERSION_STRING[[:space:]]*"\(.*\)"/\1/p' "$DEST/include/uv/version.h")"
grep -n "qtime->nsec\|new_cpuinfo" "$DEST/src/unix/qnx.c" && {
  echo "WARNING: the new version still references QNX 7 structures; re-evaluate the version" >&2
  exit 1
} || true
