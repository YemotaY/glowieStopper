; =============================================================================
; boot/login.s — Interactive login prompt, assembled by our own toolchain.
; =============================================================================
; A 512-byte real-mode MBR that:
;   1. Prints a banner over BIOS video teletype (int 0x10 / AH=0x0E).
;   2. Prompts "password: ".
;   3. Reads keys via BIOS keyboard service (int 0x16 / AH=0).
;   4. Compares against a hard-coded password ("glowie").
;   5. On match: prints "access granted", halts.
;      On mismatch: prints "denied.", prompts again.
;
; Build & boot:
;     ./tbuild.sh boot/login.s build/login.img
;     qemu-system-x86_64 -drive file=build/login.img,format=raw
;
; This is the first interactive piece of the OS whose machine bytes are
; produced entirely by the glowieStopper toolchain from a textual source.
; =============================================================================

.base 0x7C00

_start:
  FA                          ; cli
  31 C0                       ; xor    ax, ax
  8E D8                       ; mov    ds, ax
  8E C0                       ; mov    es, ax
  8E D0                       ; mov    ss, ax
  BC 00 7C                    ; mov    sp, 0x7C00
  FB                          ; sti
  FC                          ; cld

  BE @abs16:banner            ; mov    si, banner
  E8 @rel16:puts              ; call   puts

retry:
  BE @abs16:pw_prompt         ; mov    si, pw_prompt
  E8 @rel16:puts

  BF 00 05                    ; mov    di, 0x0500   ; scratch buffer
  E8 @rel16:gets

  BE 00 05                    ; mov    si, 0x0500
  BF @abs16:expected_pw       ; mov    di, expected_pw
  E8 @rel16:strcmp

  08 C0                       ; or     al, al
  75 @rel8:bad                ; jne    bad

  BE @abs16:welcome           ; mov    si, welcome
  E8 @rel16:puts
halt_loop:
  F4                          ; hlt
  EB @rel8:halt_loop          ; jmp    halt_loop

bad:
  BE @abs16:denied            ; mov    si, denied
  E8 @rel16:puts
  EB @rel8:retry              ; jmp    retry

; ---- puts: print DS:SI asciz via BIOS int 0x10 AH=0x0E ---------------------
puts:
  AC                          ; lodsb
  08 C0                       ; or     al, al
  74 @rel8:puts_end           ; jz     puts_end
  B4 0E                       ; mov    ah, 0x0E
  BB 07 00                    ; mov    bx, 0x0007
  CD 10                       ; int    0x10
  EB @rel8:puts               ; jmp    puts
puts_end:
  C3                          ; ret

; ---- gets: read keys into ES:DI, echo them, until CR; null-term + CRLF -----
gets:
gets_loop:
  B4 00                       ; mov    ah, 0
  CD 16                       ; int    0x16          ; AL = ASCII
  3C 0D                       ; cmp    al, 0x0D
  74 @rel8:gets_done          ; jz     gets_done
  AA                          ; stosb                ; ES:DI <- AL
  B4 0E                       ; mov    ah, 0x0E
  BB 07 00                    ; mov    bx, 7
  CD 10                       ; int    0x10          ; echo char
  EB @rel8:gets_loop
gets_done:
  30 C0                       ; xor    al, al
  AA                          ; stosb                ; null terminator
  B4 0E                       ; mov    ah, 0x0E
  B0 0D                       ; mov    al, 0x0D
  CD 10
  B4 0E
  B0 0A                       ; mov    al, 0x0A
  CD 10
  C3

; ---- strcmp: DS:SI vs DS:DI, AL=0 equal / AL=1 differ ----------------------
strcmp:
sc_loop:
  AC                          ; lodsb
  3A 05                       ; cmp    al, [di]
  75 @rel8:sc_ne              ; jne    sc_ne
  47                          ; inc    di
  08 C0                       ; or     al, al
  75 @rel8:sc_loop            ; jne    sc_loop       ; not end-of-string
  30 C0                       ; xor    al, al        ; equal → AL=0
  C3
sc_ne:
  B0 01                       ; mov    al, 1
  C3

; ---- data ------------------------------------------------------------------

banner:
  .string "\r\nglowieStopper v0.1  -  login required\r\n\r\n"
  .byte 0

pw_prompt:
  .string "password: "
  .byte 0

welcome:
  .string "\r\n*** access granted ***\r\n\r\nHalted. Press reset.\r\n"
  .byte 0

denied:
  .string "\r\ndenied.\r\n"
  .byte 0

expected_pw:
  .string "glowie"
  .byte 0

; ---- MBR boot signature ----------------------------------------------------
.org 0x7DFE
55 AA
