; =============================================================================
; glowieStopper Bootloader — Stage 3
; =============================================================================
; Loaded at: 0x10000 in Protected Mode (32-bit)
; Purpose:
;   1. Set up identity-mapped page tables for first 4GB
;   2. Enter 64-bit Long Mode
;   3. Load kernel from disk to high memory (0x100000 = 1MB)
;   4. Set up 64-bit GDT
;   5. Jump to kernel entry point
; =============================================================================

[BITS 32]
[ORG 0x10000]

stage3_start:
    ; =========================================================================
    ; Step 1: Check for CPUID and Long Mode support
    ; =========================================================================

    ; Check CPUID support by flipping ID flag (bit 21) in EFLAGS
    pushfd
    pop     eax
    mov     ecx, eax
    xor     eax, 1 << 21
    push    eax
    popfd
    pushfd
    pop     eax
    push    ecx
    popfd
    xor     eax, ecx
    jz      .no_long_mode

    ; Check extended CPUID
    mov     eax, 0x80000000
    cpuid
    cmp     eax, 0x80000001
    jb      .no_long_mode

    ; Check Long Mode support
    mov     eax, 0x80000001
    cpuid
    test    edx, 1 << 29       ; LM bit
    jz      .no_long_mode

    ; =========================================================================
    ; Step 2: Set up page tables for Long Mode
    ; =========================================================================
    ; Page table structure (identity-mapped first 2GB using 2MB pages):
    ;   PML4 at 0x70000 (Page Map Level 4)
    ;   PDPT at 0x71000 (Page Directory Pointer Table)
    ;   PD   at 0x72000 (Page Directory — 2MB pages)
    ; =========================================================================

    ; Clear page table memory (3 pages = 12KB)
    mov     edi, 0x70000
    mov     ecx, 0x3000 / 4    ; 12KB / 4 = 3072 dwords
    xor     eax, eax
    rep     stosd

    ; PML4[0] -> PDPT
    mov     dword [0x70000], 0x71000 | 0x03  ; Present + Writable
    mov     dword [0x70004], 0

    ; PDPT[0] -> PD
    mov     dword [0x71000], 0x72000 | 0x03  ; Present + Writable
    mov     dword [0x71004], 0

    ; PDPT[1] -> PD2 (for 1-2GB range)
    mov     dword [0x71008], 0x73000 | 0x03
    mov     dword [0x7100C], 0

    ; Clear PD2
    mov     edi, 0x73000
    mov     ecx, 0x1000 / 4
    xor     eax, eax
    rep     stosd

    ; Fill PD with 2MB pages (512 entries = 1GB)
    mov     edi, 0x72000
    mov     eax, 0x00000083     ; Present + Writable + 2MB page
    mov     ecx, 512

.fill_pd:
    mov     [edi], eax
    mov     dword [edi + 4], 0  ; High 32 bits = 0 for first 1GB
    add     eax, 0x200000       ; Next 2MB page
    add     edi, 8
    loop    .fill_pd

    ; Fill PD2 with 2MB pages (1GB - 2GB)
    mov     edi, 0x73000
    mov     eax, 0x40000083     ; Start at 1GB
    mov     ecx, 512

.fill_pd2:
    mov     [edi], eax
    mov     dword [edi + 4], 0
    add     eax, 0x200000
    add     edi, 8
    loop    .fill_pd2

    ; =========================================================================
    ; Step 3: Enable Long Mode
    ; =========================================================================

    ; Disable old paging first
    mov     eax, cr0
    and     eax, ~(1 << 31)
    mov     cr0, eax

    ; Load PML4 into CR3
    mov     eax, 0x70000
    mov     cr3, eax

    ; Enable PAE (Physical Address Extension) — required for Long Mode
    mov     eax, cr4
    or      eax, 1 << 5        ; PAE bit
    mov     cr4, eax

    ; Enable Long Mode in MSR
    mov     ecx, 0xC0000080    ; IA32_EFER MSR
    rdmsr
    or      eax, 1 << 8        ; LME (Long Mode Enable)
    wrmsr

    ; Enable paging (activates Long Mode)
    mov     eax, cr0
    or      eax, 1 << 31       ; PG bit
    ; Also ensure PE bit is set
    or      eax, 1              ; PE bit
    mov     cr0, eax

    ; =========================================================================
    ; Step 4: Load 64-bit GDT and far-jump to 64-bit code
    ; =========================================================================
    lgdt    [gdt64_descriptor]

    jmp     GDT64_CODE_SEG:stage3_long_mode

; Error handlers
.no_long_mode:
    ; Write "NO64" to VGA buffer
    mov     dword [0xB8000], 0x4F4E0x4F4F  ; "NO"
    mov     dword [0xB8004], 0x4F360x4F34  ; "64"
    hlt

; =============================================================================
; 64-bit GDT
; =============================================================================

align 16
gdt64_start:

gdt64_null:
    dq      0

gdt64_code:
    ; 64-bit code segment
    dw      0xFFFF              ; Limit
    dw      0x0000              ; Base (low)
    db      0x00                ; Base (mid)
    db      10011010b           ; Access: present, ring 0, code, exec, readable
    db      10101111b           ; Flags: 4KB gran, Long mode, Limit (high nibble)
    db      0x00                ; Base (high)

gdt64_data:
    ; 64-bit data segment
    dw      0xFFFF
    dw      0x0000
    db      0x00
    db      10010010b           ; Access: present, ring 0, data, writable
    db      10101111b           ; Flags: 4KB gran, Long mode
    db      0x00

gdt64_end:

gdt64_descriptor:
    dw      gdt64_end - gdt64_start - 1
    dq      gdt64_start

GDT64_CODE_SEG equ gdt64_code - gdt64_start   ; 0x08
GDT64_DATA_SEG equ gdt64_data - gdt64_start   ; 0x10

; =============================================================================
; 64-bit Long Mode Code
; =============================================================================
[BITS 64]

stage3_long_mode:
    ; Reload data segments
    mov     ax, GDT64_DATA_SEG
    mov     ds, ax
    mov     es, ax
    mov     fs, ax
    mov     gs, ax
    mov     ss, ax

    ; Set up 64-bit stack
    mov     rsp, 0x90000

    ; =========================================================================
    ; Load kernel from disk to 0x100000 (1MB)
    ; =========================================================================
    ; We can't use BIOS interrupts in Long Mode, so we use the
    ; ATA PIO driver to read sectors directly.
    ; Kernel starts at sector 49, size = 256 sectors (128KB initial)
    ; =========================================================================

    mov     rdi, 0x100000       ; Destination
    mov     rsi, 49             ; Starting LBA
    mov     rcx, 256            ; Sector count
    call    ata_read_sectors

    ; =========================================================================
    ; Pass boot info to kernel
    ; =========================================================================
    ; Boot info structure at 0x90000:
    ;   +0x00: Memory map pointer (0x8000)
    ;   +0x08: Memory map entry count
    ;   +0x10: Framebuffer address (from VESA info)
    ;   +0x18: Screen width
    ;   +0x20: Screen height
    ;   +0x28: Bits per pixel
    ;   +0x30: Pitch (bytes per scanline)
    ; =========================================================================

    mov     rdi, 0x90000

    ; Memory map
    mov     qword [rdi + 0x00], 0x8004        ; Memory map entries
    movzx   rax, word [0x8000]                 ; Entry count
    mov     qword [rdi + 0x08], rax

    ; Framebuffer info from VESA mode info at 0x9000
    ; VESA mode info offsets:
    ;   +0x28: PhysBasePtr (framebuffer address)
    ;   +0x12: XResolution
    ;   +0x14: YResolution
    ;   +0x19: BitsPerPixel
    ;   +0x10: BytesPerScanLine
    mov     eax, [0x9028]                      ; Framebuffer address
    mov     qword [rdi + 0x10], rax
    movzx   rax, word [0x9012]                 ; Width
    mov     qword [rdi + 0x18], rax
    movzx   rax, word [0x9014]                 ; Height
    mov     qword [rdi + 0x20], rax
    movzx   rax, byte [0x9019]                 ; BPP
    mov     qword [rdi + 0x28], rax
    movzx   rax, word [0x9010]                 ; Pitch
    mov     qword [rdi + 0x30], rax

    ; =========================================================================
    ; Jump to kernel entry point (0x100000)
    ; RDI = pointer to boot info structure
    ; =========================================================================
    mov     rdi, 0x90000
    jmp     0x100000

; =============================================================================
; ATA PIO Disk Read (64-bit)
; =============================================================================
; Input:
;   RDI = destination buffer
;   RSI = starting LBA
;   RCX = number of sectors to read
; =============================================================================
ata_read_sectors:
    push    rbx
    push    rcx
    push    rdx

    mov     rbx, rdi            ; Save destination

.read_loop:
    push    rcx                 ; Save remaining count

    ; Wait for drive ready
    mov     dx, 0x1F7           ; Status port
.wait_ready:
    in      al, dx
    test    al, 0x80            ; BSY bit
    jnz     .wait_ready
    test    al, 0x40            ; DRDY bit
    jz      .wait_ready

    ; Select drive and set LBA bits 24-27
    mov     dx, 0x1F6
    mov     rax, rsi
    shr     rax, 24
    and     al, 0x0F
    or      al, 0xE0            ; LBA mode, drive 0
    out     dx, al

    ; Sector count = 1
    mov     dx, 0x1F2
    mov     al, 1
    out     dx, al

    ; LBA low byte
    mov     dx, 0x1F3
    mov     rax, rsi
    out     dx, al

    ; LBA mid byte
    mov     dx, 0x1F4
    mov     rax, rsi
    shr     rax, 8
    out     dx, al

    ; LBA high byte
    mov     dx, 0x1F5
    mov     rax, rsi
    shr     rax, 16
    out     dx, al

    ; Send read command
    mov     dx, 0x1F7
    mov     al, 0x20            ; READ SECTORS command
    out     dx, al

    ; Wait for data ready
.wait_data:
    in      al, dx
    test    al, 0x80            ; BSY
    jnz     .wait_data
    test    al, 0x08            ; DRQ
    jz      .wait_data

    ; Read 256 words (512 bytes) from data port
    mov     dx, 0x1F0
    mov     rdi, rbx
    mov     rcx, 256
    rep     insw

    ; Advance
    add     rbx, 512
    inc     rsi

    pop     rcx
    loop    .read_loop

    pop     rdx
    pop     rcx
    pop     rbx
    ret

; Pad to 16KB
times 16384 - ($ - $$) db 0
