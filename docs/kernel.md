# Kernel Internals

## Architecture

glowieStopper uses a hybrid kernel design. Core services (memory management,
scheduling, IPC) run in kernel space. Drivers and filesystem run as
privileged kernel threads but with modular interfaces.

## Boot Sequence

1. **BIOS** loads Stage 1 MBR (512 bytes) at 0x7C00
2. **Stage 1** loads Stage 2 (8KB) via INT 13h
3. **Stage 2** enables A20, probes memory (E820), sets VESA mode (1024×768×32),
   enters protected mode, loads Stage 3
4. **Stage 3** sets up 4-level paging, enters long mode, loads kernel via
   ATA PIO to 0x100000, creates BootInfo at 0x90000, jumps to kernel_main

## Memory Management

### Physical Memory (PMM)
- Bitmap allocator, 4KB pages
- Supports up to 4GB physical memory
- `alloc_page()`, `free_page()`, `alloc_pages(count)`

### Virtual Memory (VMM)
- 4-level x86_64 page tables (PML4 → PDPT → PD → PT)
- Identity maps first 4GB with 2MB huge pages
- `map_page()`, `unmap_page()`, `virt_to_phys()`

### Heap
- Slab allocator with 8 caches: 16, 32, 64, 128, 256, 512, 1024, 2048 bytes
- `alloc(size)`, `free(ptr)`

## Process Management

### Processes
- Max 256 concurrent processes
- States: UNUSED, READY, RUNNING, BLOCKED, ZOMBIE
- Each has: PID, name, page table, kernel stack, CPU context

### Scheduler
- 4-level Multi-Level Feedback Queue (MLFQ)
- Time quanta: 5ms, 10ms, 20ms, 50ms
- Priority boost every 1000 ticks

### Threads
- Lightweight threads sharing parent process address space
- 8KB per-thread kernel stack

## IPC

### Message Passing
- Async: non-blocking send, messages queued (64 per process)
- Sync: blocking send/receive

### Shared Memory
- Named regions with reference counting
- Up to 64 shared memory segments

## Drivers

| Driver   | Hardware        | Interface       |
|----------|-----------------|-----------------|
| serial   | 16550 UART COM1 | 38400 baud      |
| pic      | 8259A PIC       | IRQs 32-47      |
| pit      | 8253/8254 PIT   | Channel 0 timer |
| keyboard | PS/2            | Scan code set 1 |
| mouse    | PS/2            | 3-byte packets  |
| ata      | ATA PIO         | LBA28           |
| vga      | VGA + VESA      | Text + LFB      |

## Filesystem

### VFS
- Abstract filesystem layer
- 16 mount points, 256 file handles
- Operations: open, close, read, write, seek, stat, readdir

### tFS
- In-memory filesystem (initial implementation)
- Default directories: `/`, `/bin`, `/dev`, `/tmp`, `/home`

## Syscalls

Invoked via x86_64 SYSCALL instruction. Number in RAX, args in
RDI, RSI, RDX, R10, R8, R9.

| # | Name     | Description        |
|---|----------|--------------------|
| 0 | exit     | Terminate process  |
| 1 | read     | Read from fd       |
| 2 | write    | Write to fd        |
| 3 | open     | Open file          |
| 4 | close    | Close fd           |
| 5 | fork     | Fork process       |
| 6 | exec     | Execute program    |
| 7 | wait     | Wait for child     |
| 8 | getpid   | Get process ID     |
| 9 | sbrk     | Grow heap          |
|10 | mmap     | Map memory         |
|11 | munmap   | Unmap memory       |
|12 | yield    | Yield CPU          |
|13 | sleep    | Sleep ms           |
|14 | kill     | Send signal        |
|15 | pipe     | Create pipe        |
|16 | dup2     | Duplicate fd       |
|17 | stat     | File status        |
|18 | lseek    | Seek in file       |
|19 | mkdir    | Create directory   |
|20 | rmdir    | Remove directory   |
|21 | unlink   | Remove file        |
|22 | getcwd   | Get working dir    |
|23 | chdir    | Change directory   |
|24 | ioctl    | Device control     |
|25 | readdir  | Read directory     |
