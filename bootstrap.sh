#!/bin/sh
# =============================================================================
# glowieStopper — Bootstrap
# =============================================================================
# The ONLY build command needed to produce a bootable disk image.
#
# This script runs ZERO C-derived project tooling. It invokes only:
#   - mkdir / rm (POSIX host-OS utilities, part of the host not the project)
#   - ./build/tools/seed  (our own 331-byte hand-crafted x86_64 ELF,
#                          links no libc, calls Linux syscalls directly)
#
# If you do not have build/tools/seed yet, bootstrap it once from hex:
#   see tools/README.md — it is 326 bytes of manually-typed hex, nothing more.
# =============================================================================

set -eu

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

SEED="./build/tools/seed"
IMG="./build/glowieStopper.img"
HEX="./boot/image.hex"

if [ ! -x "$SEED" ]; then
    echo "error: $SEED not found or not executable" >&2
    echo "       bootstrap it from tools/hex2bin.hex + toolchain/seed/seed.hex" >&2
    echo "       (see tools/README.md)" >&2
    exit 1
fi

if [ ! -f "$HEX" ]; then
    echo "error: $HEX missing" >&2
    exit 1
fi

mkdir -p build
"$SEED" < "$HEX" > "$IMG"

SIZE=$(wc -c < "$IMG")
echo "glowieStopper disk image: $IMG ($SIZE bytes)"
echo
echo "Boot with:"
echo "  qemu-system-x86_64 -drive file=$IMG,format=raw -serial stdio"
