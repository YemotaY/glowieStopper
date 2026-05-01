; =============================================================================
; boot/mbr_hello.s — A minimal 512-byte MBR assembled by tasm0.
; =============================================================================
; Demonstrates the end-to-end compilation pipeline:
;
;     mbr_hello.s  --(tasm0)-->  hex  --(seed)-->  mbr_hello.img
;
; Boot with:
;     qemu-system-x86_64 -drive file=build/mbr_hello.img,format=raw -serial stdio
;
; Behaviour: prints the banner via BIOS int 0x10, then halts.
; =============================================================================

.base 0x7C00

_start:
  FA                           ; cli
  31 C0                        ; xor    ax, ax
  8E D8                        ; mov    ds, ax
  8E C0                        ; mov    es, ax
  8E D0                        ; mov    ss, ax
  BC 00 7C                     ; mov    sp, 0x7C00
  FB                           ; sti

  BE @abs16:msg                ; mov    si, msg
print_loop:
  AC                           ; lodsb
  08 C0                        ; or     al, al
  74 @rel8:halt                ; jz     halt
  B4 0E                        ; mov    ah, 0x0E     ; BIOS teletype
  BB 07 00                     ; mov    bx, 0x0007   ; page=0, attr=gray
  CD 10                        ; int    0x10
  EB @rel8:print_loop          ; jmp    print_loop

halt:
  FA                           ; cli
spin:
  F4                           ; hlt
  EB @rel8:spin                ; jmp    spin

msg:
  .string "glowieStopper tasm0 OK\r\n"
  .byte 0

; Pad to 510 bytes, then the MBR magic 0xAA55 (little-endian = 55 AA).
.org 0x7DFE
55 AA
