#!/usr/bin/env bash
# Fetch upstream moqlivecast at a pinned commit and apply patches/.
# Upstream is referenced by URL — its history is never copied into this repo.
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"

UPSTREAM_URL="${UPSTREAM_URL:-https://github.com/runner365/moqlivecast.git}"
# A pinned commit, so everyone clones byte-identical code at any time.
# It contains: QNX build support (POSIX headers + OpenSSL cross-compile), the
# media_source C API, per-frame diagnostics (MOQ_CLIENT_DEBUG /
# MOQ_STREAM_DEBUG), and the publisher's CLI options, log file, and
# --only-video / --only-audio (used to publish video only while measuring).
# 2f207eaa relaxed the "publish needs both audio and video" check, so a
# video-only source (what a camera sends) can publish.
# 8b5ac56f made retransmissions respect cwnd and pacing instead of bypassing
# them, which removed the retransmission storms that could close the session.
# To upgrade: change the SHA here, then re-run this script and build.sh.
UPSTREAM_REF="${UPSTREAM_REF:-8b5ac56f4e75a697af6b8a509c975c88e6c2a87f}"
UP_DIR="${UP_DIR:-$ROOT/upstream}"

if [ -d "$UP_DIR/.git" ]; then
  echo "==> upstream already present, fetching $UPSTREAM_REF"
  git -C "$UP_DIR" fetch --all --tags --quiet
else
  echo "==> cloning $UPSTREAM_URL"
  git clone --quiet "$UPSTREAM_URL" "$UP_DIR"
fi

echo "==> checkout $UPSTREAM_REF"
git -C "$UP_DIR" checkout --quiet "$UPSTREAM_REF"
echo "    upstream HEAD = $(git -C "$UP_DIR" rev-parse HEAD)"

shopt -s nullglob
patches=("$ROOT"/patches/*.patch)
if [ ${#patches[@]} -eq 0 ]; then
  echo "==> no patches yet (patches/*.patch) — clean upstream checkout"
  exit 0
fi

echo "==> applying ${#patches[@]} patch(es) (idempotent)"
git -C "$UP_DIR" checkout --quiet -- .
applied=0
skipped=0
for p in "${patches[@]}"; do
  name=$(basename "$p")
  # A patch already merged upstream: if it reverse-applies cleanly, its content
  # is already there, so skip it.
  if git -C "$UP_DIR" apply --reverse --check "$p" >/dev/null 2>&1; then
    echo "    $name  (already in the source, skipped)"
    skipped=$((skipped + 1))
    continue
  fi
  if git -C "$UP_DIR" apply --index --whitespace=fix "$p"; then
    echo "    $name  (applied)"
    applied=$((applied + 1))
  else
    echo "ERROR: $name does not apply; upstream may have changed that code" >&2
    exit 1
  fi
done

echo "==> done: $UP_DIR @ $(git -C "$UP_DIR" rev-parse --short HEAD) applied=$applied skipped=$skipped"
