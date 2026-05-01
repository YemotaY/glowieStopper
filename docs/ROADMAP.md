# glowieStopper — Roadmap to a Usable, Safe, Networked OS

**Philosophy.** Every layer is verifiable from source. The trust root is
313-ish bytes of annotated hex that you can audit in an afternoon. Every
subsequent component is built by the previous one. No C-derived tool exists
anywhere in the chain — only the host OS kernel underneath `sed` and `printf`
during the one-time hex → binary extraction, which is tnC's standard and is
the smallest possible escape hatch.

This document is a checklist. Each box ships with concrete acceptance
criteria; nothing is "done" until its test passes.

---

## Layer 0 — Trust Root (DONE)

| Item | Status |
|---|---|
| `tools/hex2bin.hex` — 326 bytes, annotated, audits against Intel SDM | DONE
| `toolchain/seed/seed.hex` — 331 bytes, adds `;` comments to hex2bin's `#` | DONE
| `bootstrap/hex0_build.sh` — POSIX-only hex→bin via `sed` + `printf` | DONE
| `bootstrap/verify.sh` — proves self-identity for all binaries in the repo | DONE
| `boot/image.hex` + `bootstrap.sh` — bootable image from hex | DONE

**Acceptance:** `./bootstrap/verify.sh` exits 0.

---

## Layer 1 — Assembler (tasm0, then tasm)

| Item | Status |
|---|---|
| `toolchain/tasm0/tasm0.sh` — POSIX sh + awk preprocessor, host bootstrap | DONE
| `docs/tasm0.md` — spec | DONE
| `toolchain/tasm0/tests/hello.s` + golden test runner | DONE
| `boot/mbr_hello.s` + `boot/mbr_serial.s` — source-level bootable demos | DONE
| `boot/login.s` — interactive login prompt (BIOS keyboard + video) | DONE
| `boot/os.s` — login + PCI bus enumeration (detects RTL8139 in QEMU) | DONE
| `boot/shell.s` — multi-sector boot, interactive shell (tsh) | DONE
| `boot/desktop.s` — v0.3 desktop (env vars, scripts, TUI IDE, hardening) | DONE
| `tbuild.sh` — top-level pipeline driver (`.s → tasm0 → seed → .img`) | DONE
| Verify step 7 — end-to-end source→image compilation | DONE
| Verify step 8 — multi-sector shell image | DONE
| Verify step 9 — v0.3 desktop image (env / scripts / IDE) | DONE
| `toolchain/tasm0/tasm0.hex` — hex-encoded binary (replaces shell ver) | TBD |
| `boot/image.s` — source for `boot/image.hex` | TBD |
| `toolchain/tasm/` — full x86_64 assembler written in `.s`, assembled by tasm0 | TBD |

**Acceptance for the shell-tasm0 milestone (now reached):**
`./tbuild.sh demo` produces a 512-byte image that boots in QEMU and emits
`glowieStopper tasm0 OK` on COM1. Run `./bootstrap/verify.sh` — step 7 proves
the end-to-end pipeline.

**Acceptance for hex-tasm0 (next):** `tasm0(file.s)` and `tasm0_shell(file.s)`
produce identical output for every `.s` in the tree.

**Acceptance for tasm:** `tasm0 < boot/image.s | seed > image.img` produces
the same bytes as the current committed `boot/image.hex`.

---

## Layer 2 — Long Mode & Memory Protection

Current boot image stops at 32-bit protected mode. To run a real kernel we
need 64-bit long mode with proper paging.

| Item | Status |
|---|---|
| Build 4-level page tables (PML4 → PDPT → PD → PT) in stage 3 | TBD |
| Enable PAE (CR4.PAE) | TBD |
| Enable LME (EFER.LME) | TBD |
| Enable paging (CR0.PG) | TBD |
| Far-jump into 64-bit code segment | TBD |
| `kernel/mem/pmm.tl` bitmap allocator backed by E820 memory map | TBD |
| `kernel/mem/vmm.tl` — map kernel at higher-half (`0xFFFF800000000000`) | TBD |
| NX bit support (EFER.NXE + PTE bit 63) | DONE enabled in `security/ring3.tl` |

**Acceptance:** Kernel prints `"long mode: yes, NX: yes, 4k/2M pages: yes"` on serial and survives a deliberate NX-violation test (expected `#PF`).

---

## Layer 3 — Safety Boundary (DESIGN DONE)

| Item | Status |
|---|---|
| `kernel/security/ring3.tl` — SYSCALL/SYSRET setup, SMEP/SMAP, NX | DONE
| GDT entries for user CS/DS at ring 3 | TBD (skeleton in cpu/gdt.tl) |
| `syscall_entry.asm` — saves regs, `swapgs`, stack switch | TBD |
| `copy_from_user` / `copy_to_user` with SMAP `stac`/`clac` | DONE
| `#PF` handler routes to `-EFAULT` during user copies | TBD |
| TSS + per-CPU kernel stack | TBD |
| Page-table permission enforcement tests (user page RO, kernel page NX, etc.) | TBD |

**Acceptance:** A ring-3 process that tries (a) to execute a kernel page,
(b) to read a kernel page, (c) to execute a data-only user page, each takes a
`#GP` or `#PF` and is killed cleanly without taking the kernel with it.

---

## Layer 4 — Networking (DESIGN DONE)

| Item | Status |
|---|---|
| `kernel/pci/pci.tl` — PCI CF8/CFC enumerator | DONE
| `kernel/drivers/rtl8139.tl` — RTL8139 NIC (QEMU default) | DONE
| `kernel/net/ethernet.tl` — framing | DONE
| `kernel/net/arp.tl` — ARP cache + request/reply | DONE
| `kernel/net/ipv4.tl` — IPv4 with checksum, no fragmentation | DONE
| `kernel/net/ipv4.tl::icmp_*` — ICMP echo reply (ping works) | DONE
| `kernel/net/ipv4.tl::udp_*` — UDP bind/send | DONE
| `kernel/net/tcp.tl` — minimal TCP (SYN/ACK, send/recv, close) | TBD |
| DHCPv4 client | TBD |
| DNS resolver (stub: UDP/53 queries) | TBD |
| `kernel/drivers/e1000.tl` — Intel e1000 driver (alternative / hardware) | TBD |

**Acceptance:** From the host, `ping 10.0.2.15` replies inside QEMU with
`-netdev user,id=n0 -device rtl8139,netdev=n0`.

---

## Layer 5 — Scheduler & Processes

Current: cooperative switches in `proc/context.asm`. We need preemption.

| Item | Status |
|---|---|
| Timer (PIT @ 100 Hz or LAPIC) drives preemption | partial (PIT in boot image) |
| Round-robin scheduler with per-priority queues | TBD |
| `fork`/`exec`/`exit`/`wait` syscalls | TBD (numbers defined) |
| ELF-less binary format (`TerryExe`) loader | TBD |
| Per-process address space (separate PML4) | TBD |
| Kernel preemption points (safe in interrupts, sleep on wait) | TBD |

---

## Layer 6 — Filesystem & Block I/O

| Item | Status |
|---|---|
| ATA PIO driver in 64-bit mode | TBD |
| `TerryFS` — simple journaled flat FS | TBD design |
| VFS layer (mount, open/read/write/close/seek) | TBD skeleton |
| `/dev/null`, `/dev/zero`, `/dev/net`, `/dev/tty0` | TBD |

---

## Layer 7 — TerryLang Compiler (`tlc`)

`tasm0`-then-`tasm`-then-`tlc` is the same bootstrap shape as every
self-hosting compiler.

| Item | Status |
|---|---|
| Lexer / parser / sema / codegen TerryLang sources | DONE skeletons |
| Stage-1 `tlc_boot`: minimal subset, hand-written in `.s` | TBD |
| Stage-2 `tlc`: full compiler, compiles itself | TBD |

**Acceptance:** `tlc compiler/main.tl -o tlc2 && diff <(sha256sum tlc) <(sha256sum tlc2)` — the compiler reproduces itself byte-for-byte.

---

## Layer 8 — Userspace

| Item | Status |
|---|---|
| `tsh` — interactive shell | TBD skeleton |
| `ted` — tiny editor (arrow keys, save, quit) | TBD skeleton |
| `cat`, `ls`, `cp`, `echo`, `mv`, `rm` | TBD skeletons |
| `ping`, `curl`-subset (UDP/HTTP GET) | TBD |

---

## Layer 9 — GUI (framebuffer)

| Item | Status |
|---|---|
| VESA/VBE set + linear framebuffer | TBD |
| Bitmap font renderer | TBD skeleton |
| Double-buffered compositor | TBD skeleton |
| Minimal widget toolkit (button, label, textbox) | TBD skeletons |

---

## The Honest Numbers

| Metric | Current | Target |
|---|---|---|
| Hand-typed hex bytes to trust | 657 (326 + 331) | ≤ 1000 |
| Lines of non-TerryLang code | 0 TerryLang source; asm under 2000 lines | ≤ 4000 |
| External runtime dependencies | 0 | 0 forever |
| Lines of POSIX shell for bootstrap | ~90 across 2 scripts | ≤ 200 |
| C derivatives in the tree | 0 | 0 forever |

---

## How to Contribute a Layer

1. Pick an unchecked box above.
2. Write the TerryLang source under the corresponding `kernel/…` or
   `user/…` directory. Match the commenting style of the existing modules.
3. Add a golden-test under `test/…` that defines "done" as a binary diff
   against expected bytes or an observable hardware behaviour.
4. Update this file: flip TBD → DONE and add any new sub-tasks you discovered.
5. Run `./bootstrap/verify.sh` — it must still pass.

Every layer from here on is "tedious but tractable". That's the point.
