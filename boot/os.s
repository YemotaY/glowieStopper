; =============================================================================
; boot/os.s — login + PCI bus scan.  First "usable" glowieStopper boot image.
; =============================================================================
; A 512-byte real-mode MBR assembled by our own toolchain (tasm0 + seed) that:
;
;   1. Prints a banner.
;   2. Prompts for a password; compares against "glowie".
;   3. On match: scans PCI bus 0 and lists every device found
;      (vendor:device for each responding slot).
;      On a QEMU guest with `-device rtl8139,netdev=n0` you will see
;      the line  `  dev 03  10EC:8139`  — that is the RTL8139 NIC.
;   4. Halts.
;
; Build:
;     ./tbuild.sh boot/os.s build/os.img
; Boot:
;     qemu-system-x86_64 -drive file=build/os.img,format=raw \
;                        -netdev user,id=n0 -device rtl8139,netdev=n0
;
; Conventions:
;   - DS = ES = SS = 0, stack at 0x7C00.
;   - BX is loosely a device counter (0..31); puts and hex_nib save/restore it.
;   - 32-bit PCI config I/O uses the 0x66 operand-size prefix (works in
;     real mode on 386+; QEMU is a 386+).
; =============================================================================

.base 0x7C00

; ---- entry -----------------------------------------------------------------
_start:
  FA                          ; cli
  31 C0                       ; xor    ax, ax
  8E D8                       ; mov    ds, ax
  8E C0                       ; mov    es, ax
  8E D0                       ; mov    ss, ax
  BC 00 7C                    ; mov    sp, 0x7C00
  FB                          ; sti
  FC                          ; cld

  BE @abs16:banner
  E8 @rel16:puts

retry:
  BE @abs16:pw_prompt
  E8 @rel16:puts
  BF 00 05                    ; mov    di, 0x0500
  E8 @rel16:gets

  BE 00 05                    ; mov    si, 0x0500
  BF @abs16:expected_pw
  E8 @rel16:strcmp
  08 C0
  75 @rel8:bad

  BE @abs16:welcome
  E8 @rel16:puts

  E8 @rel16:pci_scan

halt_loop:
  F4
  EB @rel8:halt_loop

bad:
  BE @abs16:denied
  E8 @rel16:puts
  EB @rel8:retry

; ---- puts: print DS:SI asciz (preserves BX) --------------------------------
puts:
  53                          ; push   bx
puts_l:
  AC                          ; lodsb
  08 C0
  74 @rel8:puts_e
  B4 0E
  BB 07 00
  CD 10
  EB @rel8:puts_l
puts_e:
  5B                          ; pop    bx
  C3

; ---- gets: read keys into ES:DI, echo, CR-terminated; ASCIIZ + CRLF --------
gets:
  53
gets_l:
  B4 00
  CD 16
  3C 0D
  74 @rel8:gets_d
  AA
  B4 0E
  BB 07 00
  CD 10
  EB @rel8:gets_l
gets_d:
  30 C0
  AA
  B4 0E
  B0 0D
  BB 07 00
  CD 10
  B4 0E
  B0 0A
  CD 10
  5B
  C3

; ---- strcmp: DS:SI vs DS:DI; AL=0 equal, AL=1 differ -----------------------
strcmp:
sc_l:
  AC
  3A 05
  75 @rel8:sc_ne
  47
  08 C0
  75 @rel8:sc_l
  30 C0
  C3
sc_ne:
  B0 01
  C3

; ---- hex_nib: print low nibble of AL as '0'..'F' (preserves BX) ------------
hex_nib:
  53
  3C 0A
  72 @rel8:hn_d
  04 07
hn_d:
  04 30
  B4 0E
  BB 07 00
  CD 10
  5B
  C3

; ---- hex8: print AL as two hex digits (preserves BX) -----------------------
hex8:
  50                          ; push   ax
  C0 E8 04                    ; shr    al, 4
  24 0F                       ; and    al, 0x0F
  E8 @rel16:hex_nib
  58                          ; pop    ax
  24 0F
  E8 @rel16:hex_nib
  C3

; ---- hex16: print AX as four hex digits ------------------------------------
hex16:
  50
  88 E0                       ; mov    al, ah
  E8 @rel16:hex8
  58
  E8 @rel16:hex8
  C3

; ---- pci_scan: enumerate bus 0, dev 0..31, func 0 --------------------------
pci_scan:
  BE @abs16:pci_hdr
  E8 @rel16:puts

  B9 20 00                    ; mov    cx, 32
  31 DB                       ; xor    bx, bx
ps_loop:
  ; eax = 0x80000000 | (bx << 11)
  66 B8 00 00 00 80           ; mov    eax, 0x80000000
  89 D8                       ; mov    ax,  bx
  C1 E0 0B                    ; shl    ax,  11

  BA F8 0C                    ; mov    dx,  0x0CF8
  66 EF                       ; out    dx,  eax
  BA FC 0C                    ; mov    dx,  0x0CFC
  66 ED                       ; in     eax, dx

  3D FF FF                    ; cmp    ax,  0xFFFF
  74 @rel8:ps_skip            ; empty slot

  66 50                       ; push   eax

  BE @abs16:pci_row
  E8 @rel16:puts
  88 D8                       ; mov    al, bl
  E8 @rel16:hex8
  BE @abs16:pci_mid
  E8 @rel16:puts

  66 58                       ; pop    eax
  66 50                       ; push   eax
  E8 @rel16:hex16             ; vendor (low 16)
  BE @abs16:colon
  E8 @rel16:puts

  66 58                       ; pop    eax
  66 C1 E8 10                 ; shr    eax, 16
  E8 @rel16:hex16             ; device (high 16)

  BE @abs16:crlf
  E8 @rel16:puts

ps_skip:
  43                          ; inc    bx
  E2 @rel8:ps_loop
  C3

; ---- data ------------------------------------------------------------------

banner:
  .string "\r\nglowieStopper v0.1  -  login required\r\n\r\n"
  .byte 0
pw_prompt:
  .string "password: "
  .byte 0
welcome:
  .string "\r\n*** access granted ***\r\n"
  .byte 0
denied:
  .string "\r\ndenied.\r\n"
  .byte 0
expected_pw:
  .string "glowie"
  .byte 0
pci_hdr:
  .string "\r\nPCI bus 0:\r\n"
  .byte 0
pci_row:
  .string "  dev "
  .byte 0
pci_mid:
  .string "  "
  .byte 0
colon:
  .string ":"
  .byte 0
crlf:
  .string "\r\n"
  .byte 0

; ---- MBR boot signature ----------------------------------------------------
.org 0x7DFE
55 AA
