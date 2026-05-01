# Building glowieStopper

## Overview

glowieStopper has a self-bootstrapping build system. The entire toolchain —
assembler, compiler, linker — is built from a minimal hex seed.
**No external compilers, libraries, or toolchains are required.**

## Bootstrap Chain

The bootstrap process builds the toolchain from nothing:

```
hex2bin.hex     Hand-crafted x86_64 ELF (hex-to-binary converter)
    │
    ▼
seed.hex        Minimal assembler ELF (processes basic x86 mnemonics)
    │
    ▼
tasm_stage1     Temporary assembler (assembled by seed)
    │
    ▼
tasm            Full glowieStopper assembler (self-assembled by tasm_stage1)
    │
    ▼
tlc_stage1      Temporary compiler (assembled by tasm)
    │
    ▼
tlc             Full tLang compiler (self-compiled by tlc_stage1)
    │
    ▼
tlink           Linker (compiled by tlc)
```

## Build Commands

`tbuild` is the glowieStopper build tool, written in tLang itself.
No external build system (make, cmake, ninja) is used.

| Command            | Description                              |
|--------------------|------------------------------------------|
| `tbuild bootstrap` | Build toolchain from hex seed            |
| `tbuild kernel`    | Compile kernel + stdlib + GUI            |
| `tbuild userspace` | Compile shell, editor, utilities         |
| `tbuild image`     | Create bootable disk image               |
| `tbuild all`       | Full build (kernel + userspace + image)  |
| `tbuild test`      | Run all test suites                      |
| `tbuild clean`     | Remove all build artifacts               |

## Build Output

After a successful build:

```
build/
├── tools/          Bootstrapped toolchain binaries
├── boot/           Assembled bootloader stages
├── obj/            Compiled object files (.tobj)
├── bin/            Linked userspace executables
├── kernel.texe     Linked kernel executable
└── glowieStopper.img     Bootable disk image (16MB)
```

## Disk Image Layout

```
Sector  0:      Stage 1 MBR (512 bytes)
Sectors 1-16:   Stage 2 (8KB, A20/VESA/protected mode)
Sectors 17-48:  Stage 3 (16KB, long mode/paging/load kernel)
Sectors 49+:    Kernel binary (tExe format)
Remaining:      tFS filesystem (userspace binaries)
```

## Testing

```
tbuild test       # Run all test suites
```

Test suites:
- **PMM**: Physical memory allocator tests
- **VMM**: Virtual memory mapping tests
- **Scheduler**: MLFQ scheduler tests
- **Compiler**: Lexer and parser tests
- **Integration**: Full stdlib tests (string, mem, math, collections)
