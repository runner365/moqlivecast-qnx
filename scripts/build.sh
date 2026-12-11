#!/usr/bin/env bash
# One-shot cross build: dependencies -> CMake configure -> build.
#
#   ./scripts/build.sh [x86_64|aarch64] [target...]
#
# Examples:
#   ./scripts/build.sh x86_64                                   # both binaries
#   ./scripts/build.sh x86_64 moqlivecast
#   ./scripts/build.sh x86_64 flv2moqtransport_client
#   ./scripts/build.sh aarch64 moqlivecast flv2moqtransport_client
#
# OpenSSL is cross-compiled by the upstream CMake QNX branch (the openssl_ext
# target), so there is no separate step. scripts/build-openssl.sh is kept only as
# a manual debugging aid.
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"

ARCH="${1:-x86_64}"
shift || true
TARGETS=("$@")
# Default to the two binaries the README promises; the client library alone is
# not something a user following the guide wants.
[ ${#TARGETS[@]} -eq 0 ] && TARGETS=(moqlivecast flv2moqtransport_client)

case "$ARCH" in
  x86_64|aarch64) ;;
  *) echo "usage: $0 [x86_64|aarch64] [target...]" >&2; exit 2 ;;
esac

: "${QNX_TARGET:?source ~/qnx800/qnxsdp-env.sh first}"

echo "==== 1/3 dependencies (libuv >= 1.52)"
./scripts/fetch-deps.sh

echo "==== 2/3 configure CMake"
BUILD="$ROOT/build-qnx-$ARCH"
cmake -S "$ROOT/upstream" -B "$BUILD" \
  -DCMAKE_TOOLCHAIN_FILE="$ROOT/cmake/toolchain-qnx800-$ARCH.cmake" \
  -DCMAKE_BUILD_TYPE="${BUILD_TYPE:-RelWithDebInfo}" \
  -DCMAKE_C_FLAGS="-D_QNX_SOURCE" \
  -DCMAKE_CXX_FLAGS="-D_QNX_SOURCE"

echo "==== 3/3 build: ${TARGETS[*]}"
for t in "${TARGETS[@]}"; do
  cmake --build "$BUILD" --target "$t" -j"$(nproc 2>/dev/null || echo 4)"
done

echo
echo "Artifacts:"
ls -lh "$BUILD"/bin/ 2>/dev/null || true
find "$BUILD" -maxdepth 2 -name '*.a' | head -10
