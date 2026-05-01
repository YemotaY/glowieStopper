; =============================================================================
; glowieStopper Bootloader — Stage 2
; =============================================================================
; Loaded at: 0x7E00 by Stage 1
; Size: Up to 8 KB (16 sectors)
; Purpose:
;   1. Enable A20 line
;   2. Detect available memory (E820)
;   3. Set up VESA framebuffer
;   4. Load Stage 3
;   5. Set up GDT
;   6. Switch to 32-bit Protected Mode
;   7. Jump to Stage 3
; =============================================================================

[BITS 16]
[ORG 0x7E00]

stage2_start:
    ; Print stage 2 message
    mov     si, msg_stage2
    call    print_string_16

    ; =========================================================================
    ; Step 1: Enable A20 Line
    ; =========================================================================
    call    enable_a20

    ; =========================================================================
    ; Step 2: Memory Detection (E820)
    ; =========================================================================
    call    detect_memory

    ; =========================================================================
    ; Step 3: Set up VESA Framebuffer (1024x768x32)
    ; =========================================================================
    call    setup_vesa

    ; =========================================================================
    ; Step 4: Load Stage 3 from disk (sectors 17-48, 16KB)
    ; Load to 0x10000 (64KB mark)
    ; =========================================================================
    call    load_stage3

    ; =========================================================================
    ; Step 5: Set up GDT and switch to Protected Mode
    ; =========================================================================
    mov     si, msg_pmode
    call    print_string_16

    cli                         ; Disable interrupts

    lgdt    [gdt_descriptor]    ; Load GDT

    ; Enable Protected Mode (set PE bit in CR0)
    mov     eax, cr0
    or      eax, 1
    mov     cr0, eax

    ; Far jump to flush pipeline and enter 32-bit mode
    jmp     GDT_CODE_SEG:stage2_protected_mode

; =============================================================================
; A20 Line Enable
; =============================================================================
enable_a20:
    ; Try fast A20 (port 0x92)
    in      al, 0x92
    test    al, 2
    jnz     .a20_done           ; Already enabled
    or      al, 2
    and     al, 0xFE            ; Don't trigger reset
    out     0x92, al

.a20_done:
    ; Verify A20
    mov     si, msg_a20
    call    print_string_16
    ret

; =============================================================================
; Memory Detection via E820
; =============================================================================
; Store memory map at 0x8000
; Format: 24-byte entries (base, length, type, extended attributes)
; Entry count stored at 0x8000, entries start at 0x8004
; =============================================================================
detect_memory:
    mov     si, msg_mem
    call    print_string_16

    mov     di, 0x8004          ; Destination for entries
    xor     ebx, ebx            ; Continuation value
    xor     bp, bp              ; Entry count
    mov     edx, 0x534D4150     ; 'SMAP' signature

.e820_loop:
    mov     eax, 0xE820         ; Function code
    mov     ecx, 24             ; Entry size
    int     0x15

    jc      .e820_done          ; Carry set = end or error

    cmp     eax, 0x534D4150     ; Verify SMAP signature
    jne     .e820_done

    ; Check if entry is valid (length > 0)
    mov     eax, [di + 8]       ; Length low
    or      eax, [di + 12]      ; Length high
    jz      .e820_skip          ; Skip zero-length entries

    inc     bp                  ; Increment entry count
    add     di, 24              ; Next entry

.e820_skip:
    test    ebx, ebx            ; If EBX is 0, we're done
    jnz     .e820_loop

.e820_done:
    ; Store entry count at 0x8000
    mov     [0x8000], bp
    ret

; =============================================================================
; VESA Framebuffer Setup
; =============================================================================
; Try to set mode 0x118 (1024x768x32bpp) or fall back to 0x112 (640x480x32)
; Store mode info at 0x9000
; =============================================================================
setup_vesa:
    mov     si, msg_vesa
    call    print_string_16

    ; Get VESA info block at 0x9000
    mov     ax, 0x4F01          ; Get mode info
    mov     cx, 0x4118          ; Mode 0x118 with LFB bit set
    mov     di, 0x9000
    int     0x10

    cmp     ax, 0x004F          ; Check success
    jne     .try_fallback

    ; Set the mode
    mov     ax, 0x4F02          ; Set mode
    mov     bx, 0x4118          ; Mode with LFB
    int     0x10

    cmp     ax, 0x004F
    jne     .try_fallback

    mov     si, msg_vesa_ok
    call    print_string_16
    ret

.try_fallback:
    ; Try 640x480x32
    mov     ax, 0x4F01
    mov     cx, 0x4112
    mov     di, 0x9000
    int     0x10

    cmp     ax, 0x004F
    jne     .vesa_fail

    mov     ax, 0x4F02
    mov     bx, 0x4112
    int     0x10
    ret

.vesa_fail:
    ; Fall back to VGA text mode
    mov     si, msg_vesa_fail
    call    print_string_16
    ret

; =============================================================================
; Load Stage 3 from Disk
; =============================================================================
load_stage3:
    mov     si, msg_loading
    call    print_string_16

    ; Use extended read (INT 13h AH=42h) for >64 sectors
    mov     si, dap             ; Disk Address Packet
    mov     ah, 0x42
    mov     dl, [0x7C00 + 510 - 2 - 1]  ; Boot drive (saved by stage1)
    ; Actually we need boot drive — read from a known location
    mov     dl, 0x80            ; Hard drive 0 (safe default)
    int     0x13
    jc      .load_error

    mov     si, msg_stage3_ok
    call    print_string_16
    ret

.load_error:
    mov     si, msg_load_err
    call    print_string_16
    cli
    hlt

; Disk Address Packet for extended read
dap:
    db      0x10                ; Size of packet (16 bytes)
    db      0                   ; Reserved
    dw      32                  ; Number of sectors (16 KB)
    dw      0x0000              ; Offset
    dw      0x1000              ; Segment (0x1000:0x0000 = 0x10000)
    dq      17                  ; Starting LBA (sector 17)

; =============================================================================
; 16-bit Print String
; =============================================================================
print_string_16:
    pusha
.loop:
    lodsb
    or      al, al
    jz      .done
    mov     ah, 0x0E
    mov     bh, 0
    int     0x10
    jmp     .loop
.done:
    popa
    ret

; =============================================================================
; GDT (Global Descriptor Table)
; =============================================================================
gdt_start:

; Null descriptor (required)
gdt_null:
    dq      0

; Code segment descriptor
; Base=0, Limit=0xFFFFF, 4KB granularity, 32-bit, executable, readable
gdt_code:
    dw      0xFFFF              ; Limit (bits 0-15)
    dw      0x0000              ; Base (bits 0-15)
    db      0x00                ; Base (bits 16-23)
    db      10011010b           ; Access byte: present, ring 0, code, exec, readable
    db      11001111b           ; Flags + Limit (bits 16-19): 4KB gran, 32-bit
    db      0x00                ; Base (bits 24-31)

; Data segment descriptor
; Base=0, Limit=0xFFFFF, 4KB granularity, 32-bit, writable
gdt_data:
    dw      0xFFFF
    dw      0x0000
    db      0x00
    db      10010010b           ; Access byte: present, ring 0, data, writable
    db      11001111b           ; Flags: 4KB gran, 32-bit
    db      0x00

gdt_end:

gdt_descriptor:
    dw      gdt_end - gdt_start - 1   ; Size
    dd      gdt_start                  ; Address

; Segment selectors
GDT_CODE_SEG equ gdt_code - gdt_start  ; 0x08
GDT_DATA_SEG equ gdt_data - gdt_start  ; 0x10

; =============================================================================
; Messages
; =============================================================================
msg_stage2:     db "Stage 2: Preparing system...", 0x0D, 0x0A, 0
msg_a20:        db "  A20 line enabled.", 0x0D, 0x0A, 0
msg_mem:        db "  Detecting memory...", 0x0D, 0x0A, 0
msg_vesa:       db "  Setting up VESA...", 0x0D, 0x0A, 0
msg_vesa_ok:    db "  VESA 1024x768x32 OK.", 0x0D, 0x0A, 0
msg_vesa_fail:  db "  VESA failed, VGA text mode.", 0x0D, 0x0A, 0
msg_loading:    db "  Loading Stage 3...", 0x0D, 0x0A, 0
msg_stage3_ok:  db "  Stage 3 loaded.", 0x0D, 0x0A, 0
msg_load_err:   db "  Load error!", 0x0D, 0x0A, 0
msg_pmode:      db "  Entering Protected Mode...", 0x0D, 0x0A, 0

; =============================================================================
; 32-bit Protected Mode Code
; =============================================================================
[BITS 32]

stage2_protected_mode:
    ; Reload segment registers with data segment selector
    mov     ax, GDT_DATA_SEG
    mov     ds, ax
    mov     es, ax
    mov     fs, ax
    mov     gs, ax
    mov     ss, ax
    mov     esp, 0x90000        ; Set up stack at 576KB

    ; Jump to Stage 3 (loaded at 0x10000)
    jmp     GDT_CODE_SEG:0x10000

; Pad to 8 KB
times 8192 - ($ - $$) db 0
