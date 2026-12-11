#!/usr/bin/env bash
# Cross-compile OpenSSL 3.5.x for QNX (the QUIC API is required).
#
# Why build it at all:
#   - the code calls SSL_set_quic_tls_cbs, a QUIC API that only exists in
#     OpenSSL 3.5; the QNX SDP ships 3.0.x, which fails at load time with an
#     undefined symbol.
# Why static libraries:
#   - the image already contains libssl.so.3 (3.0.x); linking dynamically would
#     collide on the SONAME.
# Why the wrapper script:
#   - qcc cannot parse -MF; see scripts/qcc-nodep.
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"

ARCH="${1:-x86_64}"
case "$ARCH" in
  x86_64)
    QCC_VARIANT=gcc_ntox86_64; AR_TOOL=ntox86_64-ar
    RANLIB_TOOL=ntox86_64-ranlib; NM_TOOL=ntox86_64-nm
    OS_TARGET=linux-x86_64 ;;
  aarch64)
    QCC_VARIANT=gcc_ntoaarch64le; AR_TOOL=ntoaarch64-ar
    RANLIB_TOOL=ntoaarch64-ranlib; NM_TOOL=ntoaarch64-nm
    OS_TARGET=linux-aarch64 ;;
  *) echo "usage: $0 [x86_64|aarch64]" >&2; exit 2 ;;
esac

: "${QNX_HOST:?source ~/qnx800/qnxsdp-env.sh first}"
[ -d "$ROOT/upstream" ] || { echo "upstream/ is missing; run scripts/bootstrap.sh first" >&2; exit 1; }

SRC="$ROOT/upstream/3rdparty/openssl-3.5.8"
BUILD="$ROOT/build-qnx-$ARCH"
INSTALL="$BUILD/openssl_install"

[ -d "$SRC" ] || { echo "$SRC not found" >&2; exit 1; }

# Skip if an existing build is already a QNX build
if [ -f "$INSTALL/lib/libssl.a" ]; then
  bad=$("$QNX_HOST/usr/bin/$NM_TOOL" "$INSTALL/lib/libcrypto.a" 2>/dev/null \
        | grep -c "__errno_location" || true)
  if [ "${bad:-1}" -eq 0 ] && \
     "$QNX_HOST/usr/bin/$NM_TOOL" "$INSTALL/lib/libssl.a" 2>/dev/null \
        | grep -q SSL_set_quic_tls_cbs; then
    echo "==> OpenSSL for $ARCH is already a QNX build, skipping"
    exit 0
  fi
  echo "==> the existing OpenSSL is a host build, rebuilding"
fi

WRAP="$ROOT/scripts/qcc-nodep"
chmod +x "$WRAP"

cd "$SRC"
echo "==> Configure ($OS_TARGET, $QCC_VARIANT)"
rm -f Makefile configdata.pm
./Configure no-shared no-tests no-asm no-async no-afalgeng \
  --prefix="$ROOT/qnx-openssl/$ARCH" \
  --openssldir=/data/ssl \
  CC="$WRAP -V$QCC_VARIANT" \
  AR="$AR_TOOL" RANLIB="$RANLIB_TOOL" \
  "$OS_TARGET"

echo "==> building (libraries only; apps and tests are skipped)"
make -j"$(nproc 2>/dev/null || echo 4)" build_libs

echo "==> verifying the artifacts"
bad=$("$QNX_HOST/usr/bin/$NM_TOOL" libcrypto.a 2>/dev/null | grep -c "__errno_location" || true)
if [ "${bad:-1}" -ne 0 ]; then
  echo "ERROR: libcrypto.a still contains glibc symbols ($bad of them); it was not built with qcc" >&2
  exit 1
fi
"$QNX_HOST/usr/bin/$NM_TOOL" libssl.a 2>/dev/null | grep -q SSL_set_quic_tls_cbs || {
  echo "ERROR: libssl.a does not contain SSL_set_quic_tls_cbs" >&2; exit 1; }

mkdir -p "$INSTALL/lib" "$INSTALL/include"
cp libssl.a libcrypto.a "$INSTALL/lib/"
cp -r include/* "$INSTALL/include/"

echo "==> done: $INSTALL/lib/{libssl.a,libcrypto.a}"
