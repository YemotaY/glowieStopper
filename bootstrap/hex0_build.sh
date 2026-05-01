#!/bin/sh
# =============================================================================
# hex0_build.sh — POSIX-only hex-to-binary converter
# =============================================================================
# Builds any .hex file into its binary form using ONLY:
#   - /bin/sh (POSIX shell)
#   - sed     (POSIX)
#   - printf  (POSIX builtin in virtually every shell)
#   - tr      (POSIX)
#
# NO Python. NO xxd. NO our own binaries. NO C compiler.
#
# This is the ONE hand-typed escape hatch. After this script has produced
# `build/tools/hex2bin` once, every subsequent byte in the entire glowieStopper
# chain is produced by our own tools running our own source.
#
# Algorithm:
#   1. sed: strip comments (anything from `#` or `;` to end-of-line)
#   2. tr: collapse whitespace, lowercase the hex
#   3. printf '\xHH' for each byte pair
#
# Usage:  hex0_build.sh <input.hex> <output.bin>
# =============================================================================

set -eu

if [ $# -ne 2 ]; then
    printf 'usage: %s <input.hex> <output.bin>\n' "$0" >&2
    exit 2
fi

INPUT="$1"
OUTPUT="$2"

if [ ! -f "$INPUT" ]; then
    printf 'hex0_build: input not found: %s\n' "$INPUT" >&2
    exit 1
fi

# Step 1–2: strip comments, normalize to one long lowercase hex stream.
# sed removes `#...` and `;...` comment tails.
# tr -d '[:space:]' removes all whitespace.
# tr '[:upper:]' '[:lower:]' lowercases (just for consistency).
HEX_STREAM=$(sed -e 's/[#;].*//' "$INPUT" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')

# Sanity: length must be even (pairs of hex digits).
LEN=${#HEX_STREAM}
if [ $((LEN % 2)) -ne 0 ]; then
    printf 'hex0_build: odd number of hex digits (%s) in %s\n' "$LEN" "$INPUT" >&2
    exit 1
fi

# Sanity: all chars must be [0-9a-f].
case "$HEX_STREAM" in
    *[!0-9a-f]*)
        printf 'hex0_build: non-hex character in %s\n' "$INPUT" >&2
        exit 1 ;;
esac

# Step 3: emit raw bytes using printf '\xHH'.
# printf in any POSIX-2001 shell handles \xHH escapes in format strings.
# Build the format string in chunks to stay well under ARG_MAX even for large files.
> "$OUTPUT"

CHUNK_CHARS=4000   # 4000 hex chars = 2000 bytes per printf invocation
i=0
while [ "$i" -lt "$LEN" ]; do
    PART=$(printf '%s' "$HEX_STREAM" | cut -c $((i + 1))-$((i + CHUNK_CHARS)))
    # Transform "ab" -> "\xab" using sed (insert \x before every 2 chars).
    FMT=$(printf '%s' "$PART" | sed -e 's/../\\x&/g')
    # Use printf "$FMT" — no format specifiers, only escapes. Safe.
    # Append to output.
    printf "$FMT" >> "$OUTPUT"
    i=$((i + CHUNK_CHARS))
done

# Report.
OUT_SIZE=$(wc -c < "$OUTPUT")
printf 'hex0_build: %s -> %s (%s bytes)\n' "$INPUT" "$OUTPUT" "$OUT_SIZE" >&2
