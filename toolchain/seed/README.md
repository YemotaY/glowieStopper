# Seed Bootstrap Environment

## Philosophy

Every self-contained system must start somewhere. glowieStopper begins with a
"seed" — a tiny, hand-crafted binary that provides just enough tooling
to build the next stage.

## Bootstrap Chain

```
seed.hex (hand-written hex bytes)
    │
    ▼
hex2bin (trivial hex→binary converter)
    │
    ▼
seed_asm (minimal assembler, ~2KB machine code)
    │
    ▼
tasm_stage1 (assembler written in x86 assembly)
    │
    ▼
tasm (full assembler, self-hosting)
    │
    ▼
tlc_stage1 (tLang subset compiler in assembly)
    │
    ▼
tlc (full tLang compiler, written in tLang)
```

## The Seed Assembler

The seed assembler is hand-crafted x86_64 machine code stored as hex bytes.
It reads a simple assembly syntax from stdin and outputs raw binary to stdout.

Supported instructions in seed:
- `mov reg, imm` — Move immediate to register
- `mov reg, [addr]` — Load from memory
- `mov [addr], reg` — Store to memory
- `add reg, reg` — Add registers
- `sub reg, reg` — Subtract registers
- `cmp reg, reg` — Compare registers
- `jmp addr` — Unconditional jump
- `je addr` — Jump if equal
- `jne addr` — Jump if not equal
- `int imm` — Software interrupt
- `syscall` — System call
- `ret` — Return
- `db imm` — Define byte

This is enough to write a more capable assembler.

## Building the Seed

The seed is converted from hex to binary using `hex2bin` — a 326-byte
hand-crafted x86_64 ELF also stored as hex. See `tools/README.md` for
the one-time bootstrap of hex2bin itself.

```
hex2bin < toolchain/seed/seed.hex > toolchain/seed/seed.bin
```
