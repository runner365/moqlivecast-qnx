# Upstream changes (source-level QNX support)

This repository **carries no source patches**: the source changes QNX 8.0 needs
are merged directly into the upstream
[moqlivecast](https://github.com/runner365/moqlivecast).

This file records where those changes came from, so a reviewer can check them.

## Merged upstream

| change | upstream commit | files touched |
|---|---|---|
| complete POSIX headers (`int64_t`, `sockaddr_in6`) | [`ba473628`](https://github.com/runner365/moqlivecast/commit/ba473628858d) | `logger/logger.c`, `moq_transport_client/include/moq_transport_client.h` |
| cross-compile OpenSSL with qcc (QNX branch) | [`32cc9383`](https://github.com/runner365/moqlivecast/commit/32cc93834c0d) | `CMakeLists.txt` |
| install the whole OpenSSL header tree (`e_ostime.h` was missing) | [`bfd98970`](https://github.com/runner365/moqlivecast/commit/bfd9897071d1) | `CMakeLists.txt` |

`scripts/bootstrap.sh` checks out a **pinned commit** (`UPSTREAM_REF` in that
script), which is what makes the build reproducible.

## Why two of these had to be fixed upstream

### 1. `int64_t` was not available

```text
logger.c:40:8: error: unknown type name 'int64_t'
```

On Linux the include chain of `<sys/types.h>` happens to pull in `<stdint.h>`;
QNX does not guarantee that. This was an implicit dependency in the code — the
right fix is to include it explicitly, not to work around it in a porting layer.

### 2. OpenSSL was silently built for Linux

```text
undefined reference to `__errno_location'
undefined reference to `__ctype_b_loc'
undefined reference to `getcontext'
```

QNX satisfies CMake's `UNIX` test too, so `OPENSSL_TARGET` was selected correctly
as `linux-x86_64` / `linux-aarch64`. The real problem was that **`Configure` never
received `CC`**, so OpenSSL fell back to the system `cc` (gcc) and produced a
Linux static library.

The fix:

- pass `CC=qcc -V<variant>`, `AR` and `RANLIB` explicitly
- disable components that do not exist on QNX: `no-tests no-asm no-async no-afalgeng`
- build `build_libs` only (apps fail because qcc cannot parse `-MF`)

## The compatibility path that was kept

`scripts/bootstrap.sh` still supports `patches/*.patch`, and is **idempotent**:

- patch already in the source → skipped
- patch not yet applied → applied
- patch does not apply (conflict) → error and exit

That mechanism is kept for future experiments: when a temporary deviation from
upstream is needed, drop a patch into `patches/` and it will not conflict with the
pinned checkout.
