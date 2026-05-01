#!/bin/sh
# =============================================================================
# tasm0 — labeled-hex preprocessor (host bootstrap tool).
# =============================================================================
# Reads labeled-hex source on stdin (or from $1) and emits plain hex bytes on
# stdout, ready to be consumed by `seed` to produce a binary.
#
# This is a HOST bootstrap tool, implemented in POSIX sh + awk — the same
# escape hatch already used by bootstrap/hex0_build.sh.  The authoritative
# tasm0 will eventually be a hex-encoded binary (see docs/ROADMAP.md, Layer 1).
# Until then, the shell version proves the pipeline end-to-end:
#
#     source.s  -->  tasm0.sh  -->  hex  -->  seed  -->  bootable image
#
# Syntax summary (full spec in docs/tasm0.md):
#   ; or #              line comment
#   label:              define label = current offset
#   .base 0xHHHH        base address for absolute references
#   .org  0xHHHH        pad to (addr-base); must be forward
#   .string "text"      emit ASCII (supports \n \r \t \0 \\ \")
#   .byte  N            emit one byte (low 8 bits)
#   .skip  N            emit N zero bytes
#   .align N            zero-pad to next N-byte boundary
#   HH                  emit one literal hex byte
#   @name               4-byte LE absolute (alias of @abs32)
#   @abs16:name         2-byte LE absolute
#   @abs32:name         4-byte LE absolute
#   @abs64:name         8-byte LE absolute
#   @rel8:name          1-byte signed relative, from the byte AFTER
#   @rel16:name         2-byte signed relative, from the byte AFTER
#   @rel32:name         4-byte signed relative, from the byte AFTER
#
# Exit codes: 0 success, 2 syntax error, 1 I/O error.
# =============================================================================

set -eu
SRC="${1:--}"

exec awk '
BEGIN {
    base = 0
    pc   = 0
    nitems = 0
    err_count = 0
    for (i = 1; i < 256; i++) ord_tab[sprintf("%c", i)] = i
}

# -- Pass 1: tokenise, compute PC for each item, record label addresses. -----
{
    line = strip_comments($0)
    ntok = tok_split(line, toks)
    ti = 1
    while (ti <= ntok) {
        t = toks[ti]; ti++

        # label:
        if (length(t) > 1 && substr(t, length(t), 1) == ":") {
            name = substr(t, 1, length(t)-1)
            if (name in labels) { err("duplicate label: " name); next }
            labels[name] = pc
            continue
        }

        if (t == ".base") { base = parse_num(toks[ti]); ti++; continue }
        if (t == ".org") {
            target = parse_num(toks[ti]) - base; ti++
            if (target < pc) { err("org backward at pc=" pc); next }
            while (pc < target) { add("B", 0); pc++ }
            continue
        }
        if (t == ".string") {
            s = toks[ti]; ti++
            if (substr(s,1,1) != "\"" || substr(s,length(s),1) != "\"") {
                err(".string expects quoted literal: " s); next
            }
            body = substr(s, 2, length(s)-2)
            k = 1
            while (k <= length(body)) {
                c = substr(body, k, 1)
                if (c == "\\" && k < length(body)) {
                    nx = substr(body, k+1, 1); k += 2
                    if      (nx == "n")  { add("B", 10) }
                    else if (nx == "r")  { add("B", 13) }
                    else if (nx == "t")  { add("B",  9) }
                    else if (nx == "0")  { add("B",  0) }
                    else if (nx == "\\") { add("B", 92) }
                    else if (nx == "\"") { add("B", 34) }
                    else { err("bad escape \\" nx); next }
                } else {
                    add("B", ord_tab[c]); k++
                }
                pc++
            }
            continue
        }
        if (t == ".byte")  { add("B", parse_num(toks[ti]) % 256); ti++; pc++; continue }
        if (t == ".skip")  {
            n = parse_num(toks[ti]); ti++
            for (k = 0; k < n; k++) { add("B", 0); pc++ }
            continue
        }
        if (t == ".align") {
            n = parse_num(toks[ti]); ti++
            while ((pc % n) != 0) { add("B", 0); pc++ }
            continue
        }

        if (substr(t, 1, 6)  == "@rel8:")  { add("R1", substr(t,  7)); pc += 1; continue }
        if (substr(t, 1, 7)  == "@rel16:") { add("R2", substr(t,  8)); pc += 2; continue }
        if (substr(t, 1, 7)  == "@rel32:") { add("R4", substr(t,  8)); pc += 4; continue }
        if (substr(t, 1, 7)  == "@abs16:") { add("A2", substr(t,  8)); pc += 2; continue }
        if (substr(t, 1, 7)  == "@abs32:") { add("A4", substr(t,  8)); pc += 4; continue }
        if (substr(t, 1, 7)  == "@abs64:") { add("A8", substr(t,  8)); pc += 8; continue }
        if (substr(t, 1, 1)  == "@")       { add("A4", substr(t,  2)); pc += 4; continue }

        if (length(t) == 2 && is_hex(t)) {
            add("B", hex2int(t)); pc++
            continue
        }

        err("bad token: <" t ">")
    }
}

# -- Pass 2: emit bytes, resolving references. -------------------------------
END {
    if (err_count > 0) exit 2
    emit_pc = 0
    col = 0
    for (i = 1; i <= nitems; i++) {
        k = kind[i]; v = val[i]
        if (k == "B") { emit(v); emit_pc++; continue }

        if (k == "A2" || k == "A4" || k == "A8") {
            if (!(v in labels)) { err("undef label: " v); exit 2 }
            addr = base + labels[v]
            nb = (k == "A2" ? 2 : (k == "A4" ? 4 : 8))
            for (b = 0; b < nb; b++) emit(byte_at(addr, b))
            emit_pc += nb
            continue
        }

        if (k == "R1") {
            if (!(v in labels)) { err("undef label: " v); exit 2 }
            d = labels[v] - (emit_pc + 1)
            if (d < -128 || d > 127) { err("rel8 OOR " v " delta=" d); exit 2 }
            if (d < 0) d += 256
            emit(d); emit_pc++; continue
        }
        if (k == "R2") {
            if (!(v in labels)) { err("undef label: " v); exit 2 }
            d = labels[v] - (emit_pc + 2)
            if (d < -32768 || d > 32767) { err("rel16 OOR " v); exit 2 }
            if (d < 0) d += 65536
            emit(byte_at(d, 0)); emit(byte_at(d, 1)); emit_pc += 2; continue
        }
        if (k == "R4") {
            if (!(v in labels)) { err("undef label: " v); exit 2 }
            d = labels[v] - (emit_pc + 4)
            if (d < 0) d += 4294967296
            for (b = 0; b < 4; b++) emit(byte_at(d, b))
            emit_pc += 4; continue
        }
    }
    if (col > 0) printf "\n"
}

# ----- helpers --------------------------------------------------------------

function add(k, v) { nitems++; kind[nitems] = k; val[nitems] = v }

function emit(byte) {
    if (col > 0) printf " "
    printf "%02X", byte
    col++
    if (col >= 16) { printf "\n"; col = 0 }
}

function byte_at(n, idx,    i, v) {
    v = n
    for (i = 0; i < idx; i++) v = int(v / 256)
    return v % 256
}

function is_hex(s,    i, c) {
    for (i = 1; i <= length(s); i++) {
        c = substr(s, i, 1)
        if (!((c >= "0" && c <= "9") || (c >= "A" && c <= "F") || (c >= "a" && c <= "f")))
            return 0
    }
    return 1
}

function hex2int(s,    v, i, c) {
    v = 0
    for (i = 1; i <= length(s); i++) {
        c = substr(s, i, 1)
        if      (c >= "0" && c <= "9") v = v * 16 + (ord_tab[c] - ord_tab["0"])
        else if (c >= "A" && c <= "F") v = v * 16 + (ord_tab[c] - ord_tab["A"] + 10)
        else                            v = v * 16 + (ord_tab[c] - ord_tab["a"] + 10)
    }
    return v
}

function parse_num(s) {
    if (substr(s, 1, 2) == "0x" || substr(s, 1, 2) == "0X")
        return hex2int(substr(s, 3))
    return s + 0
}

function err(msg) { print "tasm0: " msg > "/dev/stderr"; err_count++ }

function strip_comments(line,    i, c, nx, out, inq) {
    out = ""; inq = 0
    i = 1
    while (i <= length(line)) {
        c = substr(line, i, 1)
        if (inq) {
            out = out c
            if (c == "\\" && i < length(line)) {
                i++
                out = out substr(line, i, 1)
            } else if (c == "\"") {
                inq = 0
            }
            i++
            continue
        }
        if (c == "\"") { inq = 1; out = out c; i++; continue }
        if (c == ";" || c == "#") break
        out = out c
        i++
    }
    return out
}

function tok_split(line, arr,    n, i, c, cur, inq) {
    n = 0; cur = ""; inq = 0
    for (i = 1; i <= length(line); i++) {
        c = substr(line, i, 1)
        if (inq) {
            cur = cur c
            if (c == "\"") { arr[++n] = cur; cur = ""; inq = 0 }
            else if (c == "\\" && i < length(line)) {
                i++; cur = cur substr(line, i, 1)
            }
            continue
        }
        if (c == "\"") { inq = 1; cur = "\""; continue }
        if (c == " " || c == "\t" || c == "\r") {
            if (cur != "") { arr[++n] = cur; cur = "" }
            continue
        }
        cur = cur c
    }
    if (cur != "") arr[++n] = cur
    return n
}
' "$SRC"
