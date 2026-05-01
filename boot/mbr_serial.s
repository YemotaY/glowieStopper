; =============================================================================
; boot/mbr_serial.s — MBR that prints via COM1 (observable via -serial stdio).
; =============================================================================
; Same demo as mbr_hello.s, but writes to the 16550 THR at port 0x3F8 so the
; banner appears on QEMU's serial backend instead of the BIOS video console.
;
; Boot with:
;     qemu-system-x86_64 -drive file=build/mbr_serial.img,format=raw \
;                        -serial stdio -display none
;
; You should see: glowieStopper tasm0 OK
; =============================================================================

.base 0x7C00

_start:
  FA                           ; cli
  31 C0                        ; xor    ax, ax
  8E D8                        ; mov    ds, ax
  8E C0                        ; mov    es, ax
  BC 00 7C                     ; mov    sp, 0x7C00

  BE @abs16:msg                ; mov    si, msg
  BA F8 03                     ; mov    dx, 0x03F8     ; COM1 THR

print_loop:
  AC                           ; lodsb
  08 C0                        ; or     al, al
  74 @rel8:halt                ; jz     halt
  EE                           ; out    dx, al
  EB @rel8:print_loop          ; jmp    print_loop

halt:
  F4                           ; hlt
  EB @rel8:halt                ; jmp    halt

msg:
  .string "glowieStopper tasm0 OK\r\n"
  .byte 0

.org 0x7DFE
55 AA
