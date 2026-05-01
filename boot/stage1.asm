; =============================================================================
; glowieStopper Bootloader — Stage 1 (Master Boot Record)
; =============================================================================
; Size: Exactly 512 bytes
; Loaded at: 0x7C00 by BIOS
; Purpose: Load Stage 2 from disk, transfer control
;
; Disk Layout:
;   Sector 0:      Stage 1 (this file) — 512 bytes
;   Sectors 1-16:  Stage 2 — 8 KB
;   Sectors 17-48: Stage 3 — 16 KB
;   Sectors 49+:   Kernel image
; =============================================================================

[BITS 16]
[ORG 0x7C00]

; =============================================================================
; Entry Point
; =============================================================================
stage1_start:
    ; Disable interrupts during setup
    cli

    ; Set up segments
    xor     ax, ax
    mov     ds, ax
    mov     es, ax
    mov     ss, ax
    mov     sp, 0x7C00          ; Stack grows down from our load address

    ; Enable interrupts
    sti

    ; Save boot drive number (BIOS passes it in DL)
    mov     [boot_drive], dl

    ; Print boot message
    mov     si, msg_boot
    call    print_string

    ; =========================================================================
    ; Load Stage 2 from disk (sectors 1-16, 8KB)
    ; Load to 0x7E00 (right after Stage 1)
    ; =========================================================================
    mov     ah, 0x02            ; BIOS read sectors function
    mov     al, 16              ; Number of sectors to read
    mov     ch, 0               ; Cylinder 0
    mov     cl, 2               ; Start from sector 2 (1-indexed)
    mov     dh, 0               ; Head 0
    mov     dl, [boot_drive]    ; Drive number
    mov     bx, 0x7E00          ; Buffer address (ES:BX)
    int     0x13                ; BIOS disk interrupt

    ; Check for errors
    jc      disk_error

    ; Verify we read the right number of sectors
    cmp     al, 16
    jne     disk_error

    ; Print success message
    mov     si, msg_stage2_loaded
    call    print_string

    ; Jump to Stage 2
    jmp     0x0000:0x7E00

; =============================================================================
; Subroutines
; =============================================================================

; print_string: Print null-terminated string at SI using BIOS teletype
print_string:
    pusha
.loop:
    lodsb                       ; Load byte from [SI] into AL
    or      al, al             ; Check for null terminator
    jz      .done
    mov     ah, 0x0E           ; BIOS teletype function
    mov     bh, 0              ; Page 0
    int     0x10               ; BIOS video interrupt
    jmp     .loop
.done:
    popa
    ret

; disk_error: Print error and halt
disk_error:
    mov     si, msg_disk_err
    call    print_string
    cli
    hlt

; =============================================================================
; Data
; =============================================================================
boot_drive:         db 0
msg_boot:           db "glowieStopper v0.1 - Stage 1", 0x0D, 0x0A, 0
msg_stage2_loaded:  db "Stage 2 loaded.", 0x0D, 0x0A, 0
msg_disk_err:       db "DISK ERROR!", 0x0D, 0x0A, 0

; =============================================================================
; Boot Signature
; =============================================================================
times 510 - ($ - $$) db 0      ; Pad to 510 bytes
dw 0xAA55                      ; Boot signature
