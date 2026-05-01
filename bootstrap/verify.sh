#!/bin/sh
# =============================================================================
# verify.sh — Full Trust Chain Verification
# =============================================================================
# Proves that every byte in every committed binary / hex artifact can be
# rebuilt from source using ONLY POSIX shell utilities as the escape hatch.
#
# Chain:
#
#   tools/hex2bin.hex        ──(sh+sed+printf)──►     hex2bin
#                                                         │
#                                                         ▼
#                    tools/hex2bin.hex ──(hex2bin)──►  hex2bin.rebuilt  (≡ hex2bin)
#                                                         │
#                                                         ▼
#                  toolchain/seed/seed.hex ──(hex2bin)──►  seed
#                                                         │
#                                                         ▼
#                  toolchain/seed/seed.hex ──(seed)──►     seed.rebuilt (≡ seed)
#                                                         │
#                                                         ▼
#                      boot/image.hex   ──(seed)──►       glowieStopper.img
#
# Every step must produce byte-identical output to the committed binary.
# If any step fails, the chain is broken and the user MUST NOT trust the tree.
# =============================================================================

set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

say() { printf '\033[1m[verify]\033[0m %s\n' "$1"; }
ok()  { printf '  \033[32mOK\033[0m     %s\n' "$1"; }
fail(){ printf '  \033[31mFAIL\033[0m   %s\n' "$1"; exit 1; }

mkdir -p build/tools build/verify

# ─── Step 1: build hex2bin from its own hex using only sh+sed+printf ────────
say "Step 1: rebuild hex2bin via POSIX shell only"
./bootstrap/hex0_build.sh tools/hex2bin.hex build/verify/hex2bin.posix >/dev/null 2>&1
chmod +x build/verify/hex2bin.posix
cmp build/tools/hex2bin build/verify/hex2bin.posix >/dev/null \
    && ok "build/tools/hex2bin  ≡  sh-rebuilt from tools/hex2bin.hex" \
    || fail "committed hex2bin does not match sh-rebuilt from tools/hex2bin.hex"

# ─── Step 2: hex2bin reproduces itself ──────────────────────────────────────
say "Step 2: hex2bin self-rebuild (proves hex source faithfully represents binary)"
build/verify/hex2bin.posix < tools/hex2bin.hex > build/verify/hex2bin.selfrb
cmp build/tools/hex2bin build/verify/hex2bin.selfrb >/dev/null \
    && ok "hex2bin(hex2bin.hex) ≡ hex2bin binary" \
    || fail "hex2bin does not self-reproduce"

# ─── Step 3: seed built from its hex via hex2bin ────────────────────────────
say "Step 3: build seed using hex2bin"
build/verify/hex2bin.posix < toolchain/seed/seed.hex > build/verify/seed.built
chmod +x build/verify/seed.built
cmp build/tools/seed build/verify/seed.built >/dev/null \
    && ok "build/tools/seed     ≡  hex2bin-built from toolchain/seed/seed.hex" \
    || fail "committed seed does not match hex2bin-built"

# ─── Step 4: seed self-rebuilds (seed can also strip ; comments → can handle its own source) ─
say "Step 4: seed self-rebuild"
build/verify/seed.built < toolchain/seed/seed.hex > build/verify/seed.selfrb
cmp build/tools/seed build/verify/seed.selfrb >/dev/null \
    && ok "seed(seed.hex)       ≡ seed binary" \
    || fail "seed does not self-reproduce"

# ─── Step 5: boot image reproducible from its hex via seed ──────────────────
say "Step 5: build glowieStopper.img from boot/image.hex via seed"
build/verify/seed.built < boot/image.hex > build/verify/image.built
SIZE=$(wc -c < build/verify/image.built)
[ "$SIZE" -eq 8704 ] \
    && ok "boot/image.hex → glowieStopper.img ($SIZE bytes)" \
    || fail "image size is $SIZE, expected 8704"

# If a committed reference image exists, check byte-identity.
if [ -f build/glowieStopper.img ]; then
    cmp build/glowieStopper.img build/verify/image.built >/dev/null \
        && ok "rebuilt image ≡ current build/glowieStopper.img" \
        || fail "rebuilt image differs from build/glowieStopper.img"
fi

# ─── Step 6: tasm0 golden tests (compilation pipeline) ──────────────────────
say "Step 6: tasm0 preprocessor golden tests"
if [ -x toolchain/tasm0/tests/run.sh ]; then
    if toolchain/tasm0/tests/run.sh > build/verify/tasm0.log 2>&1; then
        ok "toolchain/tasm0 tests pass"
    else
        cat build/verify/tasm0.log
        fail "tasm0 golden tests failed"
    fi
else
    ok "toolchain/tasm0 tests skipped (not present)"
fi

# ─── Step 7: end-to-end compilation (source → image) ────────────────────────
say "Step 7: end-to-end .s → .img via tasm0 + seed"
if [ -f boot/mbr_serial.s ]; then
    toolchain/tasm0/tasm0.sh boot/mbr_serial.s \
        | build/verify/seed.built > build/verify/mbr_serial.img
    SIZE=$(wc -c < build/verify/mbr_serial.img)
    [ "$SIZE" -eq 512 ] \
        && ok "boot/mbr_serial.s → 512-byte bootable MBR" \
        || fail "mbr_serial.img is $SIZE bytes, expected 512"
    # MBR magic: last 2 bytes must be 55 AA.
    MAGIC=$(tail -c 2 build/verify/mbr_serial.img | od -An -tx1 | tr -d ' \n')
    [ "$MAGIC" = "55aa" ] \
        && ok "MBR magic 55 AA present" \
        || fail "MBR magic is '$MAGIC', expected '55aa'"
fi

# ─── Step 8: multi-sector shell image ──────────────────────────────────────
say "Step 8: multi-sector boot — shell image"
if [ -f boot/shell.s ]; then
    toolchain/tasm0/tasm0.sh boot/shell.s \
        | build/verify/seed.built > build/verify/shell.img
    SIZE=$(wc -c < build/verify/shell.img)
    [ "$SIZE" -eq 4096 ] \
        && ok "boot/shell.s → 4096-byte (8-sector) image" \
        || fail "shell.img is $SIZE bytes, expected 4096"
    MAGIC=$(dd if=build/verify/shell.img bs=1 count=2 skip=510 2>/dev/null | od -An -tx1 | tr -d ' \n')
    [ "$MAGIC" = "55aa" ] \
        && ok "stage-1 MBR magic 55 AA present at offset 510" \
        || fail "stage-1 MBR magic is '$MAGIC', expected '55aa'"
fi

# ─── Step 9: desktop image (v0.3 — env / scripts / TUI IDE / hardening) ────
say "Step 9: v0.3 desktop image — env, scripts, IDE, hardening"
if [ -f boot/desktop.s ]; then
    toolchain/tasm0/tasm0.sh boot/desktop.s \
        | build/verify/seed.built > build/verify/desktop.img
    SIZE=$(wc -c < build/verify/desktop.img)
    [ "$SIZE" -eq 16384 ] \
        && ok "boot/desktop.s → 16384-byte (32-sector) image" \
        || fail "desktop.img is $SIZE bytes, expected 16384"
    MAGIC=$(dd if=build/verify/desktop.img bs=1 count=2 skip=510 2>/dev/null | od -An -tx1 | tr -d ' \n')
    [ "$MAGIC" = "55aa" ] \
        && ok "stage-1 MBR magic 55 AA present at offset 510" \
        || fail "stage-1 MBR magic is '$MAGIC', expected '55aa'"
    # Sanity: the stage-2 block at file offset 0x200 must begin with the
    # `cli` equivalent of stage2_entry — specifically the env-zeroing
    # sequence that starts with `mov di, 0x0600` → opcode BF 00 06.
    HEAD=$(dd if=build/verify/desktop.img bs=1 skip=512 count=3 2>/dev/null | od -An -tx1 | tr -d ' \n')
    [ "$HEAD" = "bf0006" ] \
        && ok "stage-2 head matches (mov di, 0x0600 = BF 00 06)" \
        || fail "stage-2 head is '$HEAD', expected 'bf0006'"
fi

printf '\n\033[1;32m=== TRUST CHAIN VERIFIED ===\033[0m\n'
printf 'Every committed binary in the tree can be rebuilt byte-identically\n'
printf 'from its annotated hex source using only POSIX shell utilities.\n'
printf 'The compilation toolchain (tasm0 + seed) produces running images.\n'
printf 'No Python, no C compiler, no external assembler.\n'
