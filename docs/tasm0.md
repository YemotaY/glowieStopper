# tasm0 — Labeled-Hex Preprocessor

`tasm0` is the first rung of the glowieStopper assembler ladder. It is
**not** a real assembler — it knows no mnemonics. It is a *labeled-hex
preprocessor*: you write the machine bytes yourself, but tasm0 lets you
attach symbolic names to offsets and use those names in jumps, calls, and
data pointers.

The shell implementation (`toolchain/tasm0/tasm0.sh`) is a bootstrap host
tool, implemented in POSIX `sh` + `awk` — the same escape hatch already
used by `bootstrap/hex0_build.sh`. The authoritative tasm0 will
eventually be a hex-encoded binary, at which point the shell version
becomes a provenance witness.

## Pipeline

```
source.s  ──(tasm0)──▶  hex  ──(seed)──▶  image.img  ──▶  QEMU / hardware
```

## Syntax

### Comments

```
; this is a comment
# so is this
```

Comments are stripped line-wise but respect quoted strings.

### Literal bytes

Two-hex-digit tokens are emitted as one byte:

```
FA 31 C0
```

### Labels

Define with `name:`; reference with `@name` family.

```
loop:
  90                      ; nop
  EB @rel8:loop           ; jmp loop   (1-byte signed relative)
```

### Reference forms

| Form            | Size | Semantics                                          |
|-----------------|------|----------------------------------------------------|
| `@name`         | 4 B  | LE absolute (base + offset) — alias of `@abs32:`   |
| `@abs16:name`   | 2 B  | LE absolute                                         |
| `@abs32:name`   | 4 B  | LE absolute                                         |
| `@abs64:name`   | 8 B  | LE absolute                                         |
| `@rel8:name`    | 1 B  | signed displacement from the byte AFTER the rel8   |
| `@rel16:name`   | 2 B  | signed displacement from the byte AFTER the rel16  |
| `@rel32:name`   | 4 B  | signed displacement from the byte AFTER the rel32  |

Relatives are computed exactly as x86 encodes short/near jumps and calls.

### Directives

| Directive          | Effect                                                    |
|--------------------|-----------------------------------------------------------|
| `.base 0xHHHH`     | Set base address for absolute references.                 |
| `.org  0xHHHH`     | Zero-pad forward until current offset == `addr - base`.  |
| `.string "text"`   | Emit ASCII. Escapes: `\n \r \t \0 \\ \"`.                 |
| `.byte  N`         | Emit one byte (low 8 bits of `N`).                        |
| `.skip  N`         | Emit `N` zero bytes.                                      |
| `.align N`         | Zero-pad to the next `N`-byte boundary.                   |

Numbers accept either decimal (`42`) or hex (`0x2A`).

## Output format

Plain uppercase hex, two characters per byte, space-separated, 16 bytes
per line. Identical to the format `seed` already consumes, so:

```sh
./toolchain/tasm0/tasm0.sh file.s | ./build/tools/seed > file.img
```

produces a binary file.

## Example — minimal bootable MBR

See [boot/mbr_hello.s](../boot/mbr_hello.s) and
[boot/mbr_serial.s](../boot/mbr_serial.s).

## Self-test

```
./toolchain/tasm0/tests/run.sh
```

Each `foo.s` is expected to assemble to `foo.hex.expected` byte-for-byte.

## Non-goals (for tasm0; deferred to `tasm`)

- Mnemonic encoding (`mov`, `jmp`, `push`, etc.).
- Expression evaluation beyond simple hex/decimal literals.
- ELF/PE/TerryExe object output.
- Macros.

These belong to the next rung: `tasm`, written in tasm0 labeled-hex,
which will be a real assembler that produces the final kernel objects.
