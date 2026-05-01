# glowieStopper — Complete Architecture Document

**Version:** 0.1.0
**Date:** April 2026
**Target:** x86_64 (primary), ARM64/RISC-V (future)

---

## High-Level Architecture Diagram

```
┌─────────────────────────────────────────────────────────────────┐
│                     USER SPACE                                  │
│  ┌──────────┐  ┌──────────┐  ┌──────────┐  ┌───────────────┐  │
│  │  Shell    │  │  Editor  │  │  Apps    │  │  tLang    │  │
│  │ (tsh)     │  │ (ted)    │  │          │  │  Compiler     │  │
│  └────┬─────┘  └────┬─────┘  └────┬─────┘  └───────┬───────┘  │
│       │              │             │                │           │
│  ┌────┴──────────────┴─────────────┴────────────────┴───────┐  │
│  │              glowieStopper Standard Library (libt)           │  │
│  │  ┌─────┐ ┌──────┐ ┌──────┐ ┌──────┐ ┌───────┐ ┌──────┐ │  │
│  │  │ I/O │ │String│ │ Math │ │Memory│ │Format │ │ Net  │ │  │
│  └──┴─────┴─┴──────┴─┴──────┴─┴──────┴─┴───────┴─┴──────┴─┘  │
│                           │                                     │
│  ┌────────────────────────┴─────────────────────────────────┐  │
│  │              GUI System (t_gui)                        │  │
│  │  ┌──────────┐ ┌──────────┐ ┌────────┐ ┌──────────────┐  │  │
│  │  │Compositor│ │ Widgets  │ │ Fonts  │ │ Event System │  │  │
│  │  └──────────┘ └──────────┘ └────────┘ └──────────────┘  │  │
│  └──────────────────────────────────────────────────────────┘  │
├─────────────────────────────────────────────────────────────────┤
│                    SYSCALL INTERFACE                             │
├─────────────────────────────────────────────────────────────────┤
│                     KERNEL SPACE                                │
│  ┌──────────────────────────────────────────────────────────┐  │
│  │                  glowieStopper Kernel                           │  │
│  │  ┌─────────┐ ┌─────────┐ ┌──────────┐ ┌─────────────┐  │  │
│  │  │ Process │ │ Memory  │ │Scheduler │ │    IPC      │  │  │
│  │  │ Manager │ │ Manager │ │          │ │             │  │  │
│  │  └─────────┘ └─────────┘ └──────────┘ └─────────────┘  │  │
│  │  ┌─────────┐ ┌─────────┐ ┌──────────┐ ┌─────────────┐  │  │
│  │  │  VFS    │ │Interrupt│ │  Timer   │ │  Syscall    │  │  │
│  │  │         │ │ Handler │ │          │ │  Dispatch   │  │  │
│  │  └─────────┘ └─────────┘ └──────────┘ └─────────────┘  │  │
│  └──────────────────────────────────────────────────────────┘  │
│  ┌──────────────────────────────────────────────────────────┐  │
│  │           Hardware Abstraction Layer (HAL)                │  │
│  │  ┌──────┐ ┌───────┐ ┌───────┐ ┌──────┐ ┌────────────┐  │  │
│  │  │ CPU  │ │ Video │ │ Disk  │ │ KBD  │ │   Mouse    │  │  │
│  │  └──────┘ └───────┘ └───────┘ └──────┘ └────────────┘  │  │
│  └──────────────────────────────────────────────────────────┘  │
├─────────────────────────────────────────────────────────────────┤
│                     BOOTLOADER                                  │
│  ┌─────────────┐  ┌──────────────┐  ┌────────────────────┐    │
│  │  Stage 1    │  │   Stage 2    │  │  Stage 3 (Kernel   │    │
│  │  (512 bytes)│  │  (Real→Prot) │  │   Loader)          │    │
│  │  MBR/Boot   │  │  A20, GDT    │  │  Long Mode, Load   │    │
│  └─────────────┘  └──────────────┘  └────────────────────┘    │
├─────────────────────────────────────────────────────────────────┤
│                     BARE METAL (x86_64)                         │
└─────────────────────────────────────────────────────────────────┘
```

---

## Bootstrap Roadmap: From Nothing → Fully Working OS

### Phase 0: Seed Environment (Week 1-2)
1. Hand-craft `hex2bin` — a 326-byte x86_64 ELF that converts hex dumps to binary (tools/hex2bin.hex)
2. Hand-craft a minimal x86_64 assembler in raw machine code (seed assembler)
3. Use the seed assembler to write a better assembler (`tasm`)
4. Use `tasm` to write a minimal compiler for a subset of tLang

### Phase 1: Bootloader (Week 2-4)
1. Stage 1: MBR boot sector (512 bytes, real mode)
2. Stage 2: Real-mode → Protected mode transition, A20 gate, GDT
3. Stage 3: Protected → Long mode, load kernel, set up page tables

### Phase 2: Kernel Foundation (Week 4-8)
1. Serial/VGA console output
2. GDT/IDT setup in 64-bit mode
3. Physical memory manager (bitmap allocator)
4. Virtual memory manager (4-level page tables)
5. Interrupt handling (PIC/APIC, keyboard, timer)
6. Basic process structures and context switching

### Phase 3: Kernel Services (Week 8-12)
1. Preemptive scheduler (round-robin + priority)
2. System call interface
3. VFS layer + in-memory filesystem (tFS)
4. IPC (message passing + shared memory)
5. ELF-style binary loader (tExe format)

### Phase 4: Toolchain (Week 12-16)
1. Full assembler (`tasm`) — self-hosting
2. tLang compiler (`tlc`) — multi-pass, generates native x86_64
3. Linker (`tlink`) — produces tExe binaries
4. The toolchain recompiles itself on glowieStopper (self-hosting achieved)

### Phase 5: Standard Library & Userspace (Week 16-20)
1. `libt` — full standard library
2. `tsh` — shell
3. `ted` — text editor
4. Core utilities (ls, cat, cp, mv, etc.)

### Phase 6: GUI (Week 20-24)
1. Framebuffer driver
2. Font renderer (bitmap fonts, then outline)
3. Compositing window manager
4. Widget toolkit
5. Desktop environment

### Phase 7: Self-Hosting & Polish (Week 24+)
1. Full self-hosting: glowieStopper builds glowieStopper
2. Disk installer
3. Network stack (optional Phase 8)
4. Documentation and test suite

---

## Component Designs

See individual files in each component directory for detailed specifications.

---

## Key Technical Challenges

### 1. Bootstrapping Without External Tools
**Problem:** We need an assembler to write code, but we have no assembler.
**Solution:** Hand-craft a minimal assembler in raw x86 machine code (hex). This "seed assembler" is ~2KB of hand-written bytes that can assemble a more capable assembler.

### 2. Transitioning to 64-bit Long Mode
**Problem:** x86 boots in 16-bit real mode. Getting to 64-bit requires multiple mode transitions.
**Solution:** Three-stage bootloader: Real → Protected → Long mode, with careful GDT/page table setup at each transition.

### 3. Memory Management Without malloc
**Problem:** The kernel needs dynamic memory before any allocator exists.
**Solution:** Use a static boot-time bitmap allocator for physical pages, then build a slab allocator for kernel objects on top.

### 4. Self-Hosting Compiler
**Problem:** The compiler needs to compile itself.
**Solution:** Bootstrap in stages: hand-assembled seed → minimal assembler → subset compiler → full compiler. Each stage builds the next.

### 5. GUI Without GPU Drivers
**Problem:** Modern GPUs need complex drivers.
**Solution:** Use VESA/VBE framebuffer (set during boot) for initial graphics. Software rendering with double-buffering. Later: basic GPU driver for acceleration.

---

## File/Module Structure

```
glowieStopper/
├── ARCHITECTURE.md          # This file
├── README.md                # Project overview
│
├── boot/                    # Bootloader
│   ├── stage1.asm           # MBR boot sector (512 bytes)
│   ├── stage2.asm           # Real→Protected mode
│   ├── stage3.asm           # Protected→Long mode + kernel load
│   ├── gdt.asm              # GDT definitions
│   └── disk.asm             # Disk I/O routines
│
├── kernel/                  # Kernel
│   ├── main.tl              # Kernel entry point
│   ├── cpu/                 # CPU management
│   │   ├── gdt.tl
│   │   ├── idt.tl
│   │   ├── isr.asm          # Interrupt service routines (asm stubs)
│   │   └── smp.tl           # Multi-processor support
│   ├── mem/                 # Memory management
│   │   ├── pmm.tl           # Physical memory manager
│   │   ├── vmm.tl           # Virtual memory manager
│   │   └── heap.tl          # Kernel heap (slab allocator)
│   ├── proc/                # Process management
│   │   ├── process.tl
│   │   ├── scheduler.tl
│   │   ├── context.asm      # Context switch (asm)
│   │   └── thread.tl
│   ├── ipc/                 # Inter-process communication
│   │   ├── message.tl
│   │   └── shm.tl
│   ├── fs/                  # Filesystem
│   │   ├── vfs.tl
│   │   └── tfs.tl
│   ├── drivers/             # Built-in drivers
│   │   ├── serial.tl
│   │   ├── vga.tl
│   │   ├── keyboard.tl
│   │   ├── mouse.tl
│   │   ├── pit.tl           # Programmable Interval Timer
│   │   ├── pic.tl           # PIC/APIC
│   │   └── ata.tl           # ATA disk driver
│   ├── syscall/             # System call interface
│   │   ├── dispatch.tl
│   │   └── table.tl
│   └── hal/                 # Hardware Abstraction Layer
│       ├── hal.tl
│       ├── x86_64/
│       │   ├── cpu.tl
│       │   ├── io.tl
│       │   └── paging.tl
│       ├── arm64/           # (Future)
│       └── riscv/           # (Future)
│
├── lang/                    # tLang specification & compiler
│   ├── SPEC.md              # Language specification
│   ├── grammar.txt          # Formal grammar
│   ├── compiler/            # tLang compiler (tlc)
│   │   ├── lexer.tl
│   │   ├── parser.tl
│   │   ├── ast.tl
│   │   ├── sema.tl          # Semantic analysis
│   │   ├── codegen.tl       # x86_64 code generation
│   │   └── main.tl
│   └── examples/
│       ├── hello.tl
│       └── fibonacci.tl
│
├── toolchain/               # Assembler, Linker
│   ├── seed/                # Seed bootstrap
│   │   ├── seed.hex         # Hand-crafted seed assembler (hex)
│   │   └── README.md
│   ├── tasm/                # glowieStopper Assembler
│   │   ├── main.tl
│   │   ├── lexer.tl
│   │   ├── encoder.tl
│   │   └── elf.tl
│   └── tlink/               # glowieStopper Linker
│       ├── main.tl
│       └── texe.tl
│
├── lib/                     # Standard Library (libt)
│   ├── core/
│   │   ├── types.tl
│   │   ├── mem.tl
│   │   ├── string.tl
│   │   └── math.tl
│   ├── io/
│   │   ├── print.tl
│   │   ├── file.tl
│   │   └── stream.tl
│   ├── collections/
│   │   ├── list.tl
│   │   ├── map.tl
│   │   └── ring.tl
│   └── sys/
│       ├── syscall.tl
│       └── process.tl
│
├── gui/                     # GUI System
│   ├── fb/                  # Framebuffer
│   │   └── framebuffer.tl
│   ├── render/              # Rendering
│   │   ├── canvas.tl
│   │   ├── font.tl
│   │   └── bitmap.tl
│   ├── wm/                  # Window Manager
│   │   ├── compositor.tl
│   │   ├── window.tl
│   │   └── desktop.tl
│   ├── widgets/             # Widget Toolkit
│   │   ├── button.tl
│   │   ├── textbox.tl
│   │   ├── label.tl
│   │   └── panel.tl
│   ├── event/               # Event System
│   │   └── event.tl
│   └── assets/
│       └── font8x8.bin      # Built-in bitmap font
│
├── user/                    # Userspace Programs
│   ├── tsh/                 # Shell
│   │   └── main.tl
│   ├── ted/                 # Text Editor
│   │   └── main.tl
│   └── utils/               # Core Utilities
│       ├── ls.tl
│       ├── cat.tl
│       ├── echo.tl
│       └── cp.tl
│
├── test/                    # Test Infrastructure
│   ├── framework/
│   │   └── test.tl
│   ├── boot/
│   │   └── test_boot.tl      # QEMU boot tests
│   ├── kernel/
│   │   ├── test_pmm.tl
│   │   ├── test_vmm.tl
│   │   └── test_scheduler.tl
│   ├── lang/
│   │   └── test_compiler.tl
│   └── integration/
│       └── test_full.tl      # Full system integration tests
│
├── tools/                   # Build & development tools
│   ├── README.md            # Bootstrap instructions
│   ├── hex2bin.hex          # Hex-to-binary converter (hand-crafted x86_64 ELF)
│   ├── tbuild.tl            # Build orchestrator (tLang)
│   ├── mkimage.tl           # Create disk image (tLang)
│   └── qemu-run.tl          # QEMU launcher (tLang, testing only)
│
└── docs/                    # Documentation
    ├── bootstrap.md
    ├── kernel.md
    ├── tlang.md
    └── gui.md
```

---

## Testing Strategy

### Level 1: Unit Tests (per component)
- Each kernel subsystem has unit tests that run in a test harness
- Tests are compiled with tLang and run inside QEMU
- Serial output captures test results

### Level 2: Integration Tests
- Boot tests: verify the bootloader reaches the kernel
- Kernel tests: verify memory allocation, scheduling, IPC
- Run via QEMU with automated serial monitoring

### Level 3: System Tests
- Full boot → shell → run programs
- GUI interaction tests via framebuffer capture
- Self-hosting test: glowieStopper recompiles itself

### Level 4: Regression Tests
- Every bug fix includes a regression test
- CI runs full test suite on every change

### QEMU Test Harness

QEMU is a **testing-only** convenience tool — it is not part of the glowieStopper
build chain. glowieStopper can also be tested on real hardware by flashing the image.

```
tbuild test              # Run unit/integration tests
tbuild image             # Create disk image
tools/qemu-run glowieStopper.img  # Launch in QEMU (compiled tLang tool)
```

The `qemu-run` tool (written in tLang, compiled by `tlc`) invokes QEMU
via `exec` syscall. Serial output is captured for automated test validation.
