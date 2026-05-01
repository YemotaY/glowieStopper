; =============================================================================
; boot/shell.s  -  glowieStopper interactive shell (multi-sector boot).
; =============================================================================
; Layout on disk (and in RAM once stage 1 has loaded stage 2):
;
;   file offset   load addr   content
;   ------------  ----------  --------------------------------------------
;   0x0000-0x01FF 0x7C00      Stage 1: MBR, reads sectors 2..8 to 0x7E00
;   0x0200-0x0FFF 0x7E00      Stage 2: login + shell + command handlers
;
; Because file-offset + 0x7C00 == load-address for every byte, a single
; `.base 0x7C00` makes all absolute label references resolve correctly.
;
; Commands implemented:
;   help      - list commands
;   echo ARG  - print ARG
;   clear     - clear the screen
;   ver       - print version
;   uptime    - read the BIOS tick counter (rough seconds since boot)
;   mem       - BIOS conventional memory size (int 12h)
;   pci       - enumerate PCI bus 0
;   reboot    - warm-reboot the machine
;   halt      - hlt forever
;   logout    - return to the login prompt
;
; Build:
;     ./tbuild.sh boot/shell.s build/shell.img
; Boot:
;     qemu-system-x86_64 -drive file=build/shell.img,format=raw
; Login password: glowie
; =============================================================================

.base 0x7C00

; ############################################################################
; ##  STAGE 1 -- MBR (512 bytes, at 0x7C00)                                  ##
; ############################################################################

_start:
  FA                          ; cli
  31 C0                       ; xor    ax, ax
  8E D8                       ; mov    ds, ax
  8E C0                       ; mov    es, ax
  8E D0                       ; mov    ss, ax
  BC 00 7C                    ; mov    sp, 0x7C00
  FB                          ; sti
  FC                          ; cld

  ; BIOS leaves boot-drive number in DL.  Save it before we touch DL.
  88 16 @abs16:boot_drive     ; mov    [boot_drive], dl

  ; Read 7 sectors, CHS(0,0,2), to 0000:7E00.
  B4 02                       ; mov    ah, 0x02
  B0 07                       ; mov    al, 7           ; sectors
  B5 00                       ; mov    ch, 0           ; cylinder
  B1 02                       ; mov    cl, 2           ; sector (1-based)
  B6 00                       ; mov    dh, 0           ; head
  8A 16 @abs16:boot_drive     ; mov    dl, [boot_drive]
  BB 00 7E                    ; mov    bx, 0x7E00
  CD 13                       ; int    0x13
  72 @rel8:disk_err           ; jc     disk_err

  E9 @rel16:stage2_entry      ; jmp    stage2_entry

disk_err:
  BE @abs16:err_disk
  E8 @rel16:s1_puts
s1_halt:
  F4
  EB @rel8:s1_halt

; ---- tiny puts usable in stage 1 only --------------------------------------
s1_puts:
  AC
  08 C0
  74 @rel8:s1_puts_e
  B4 0E
  BB 07 00
  CD 10
  EB @rel8:s1_puts
s1_puts_e:
  C3

err_disk:
  .string "disk error\r\n"
  .byte 0

boot_drive:
  .byte 0

; Pad to byte 510, then the MBR magic.
.org 0x7DFE
55 AA


; ############################################################################
; ##  STAGE 2 -- login + shell (loaded at 0x7E00)                            ##
; ############################################################################

stage2_entry:
  ; (Segments already zero, stack at 0x7C00 from stage 1.)
  BE @abs16:banner
  E8 @rel16:puts

login_loop:
  BE @abs16:pw_prompt
  E8 @rel16:puts
  BF 00 05                    ; mov    di, 0x0500       ; input buffer
  E8 @rel16:gets
  BE 00 05                    ; mov    si, 0x0500
  BF @abs16:expected_pw
  E8 @rel16:strcmp
  08 C0
  75 @rel8:login_bad
  BE @abs16:msg_welcome
  E8 @rel16:puts
  E9 @rel16:shell_loop

login_bad:
  BE @abs16:msg_denied
  E8 @rel16:puts
  EB @rel8:login_loop

; ---- main shell REPL -------------------------------------------------------
shell_loop:
  BE @abs16:prompt
  E8 @rel16:puts
  BF 00 05                    ; mov    di, 0x0500
  E8 @rel16:gets
  ; Empty line?  just re-prompt.
  80 3E 00 05 00              ; cmp    byte [0x0500], 0
  74 @rel8:shell_loop

  ; Tokenise: find first space or NUL; null-terminate the command word;
  ; SI := command word, DI := argument pointer (or pointer to 0).
  BE 00 05                    ; mov    si, 0x0500
  89 F7                       ; mov    di, si
tok_scan:
  8A 05                       ; mov    al, [di]
  08 C0
  74 @rel8:tok_done_no_args
  3C 20                       ; cmp    al, ' '
  74 @rel8:tok_space
  47                          ; inc    di
  EB @rel8:tok_scan
tok_space:
  ; Replace the space with a NUL and advance DI past any further spaces.
  C6 05 00                    ; mov    byte [di], 0
  47                          ; inc    di
tok_skip:
  8A 05                       ; mov    al, [di]
  3C 20
  75 @rel8:tok_done
  47
  EB @rel8:tok_skip
tok_done_no_args:
  ; DI already points to the NUL, which is a valid empty-arg pointer.
tok_done:

  ; Dispatch: walk cmd_table.  Each entry is {name_ptr_le:2, handler_ptr:2}.
  BB @abs16:cmd_table         ; mov    bx, cmd_table
disp_loop:
  8B 07                       ; mov    ax, [bx]         ; name ptr
  09 C0                       ; or     ax, ax
  74 @rel8:disp_unknown
  89 C6                       ; mov    si, ax
  57                          ; push   di               ; save arg ptr
  56                          ; push   si               ; save name ptr
  BF 00 05                    ; mov    di, 0x0500       ; compare cmd word
  E8 @rel16:streq_word
  5E                          ; pop    si
  5F                          ; pop    di
  08 C0
  74 @rel8:disp_hit
  83 C3 04                    ; add    bx, 4
  EB @rel8:disp_loop

disp_unknown:
  BE @abs16:msg_unknown
  E8 @rel16:puts
  E9 @rel16:shell_loop

disp_hit:
  ; Call the handler at [bx+2] with SI=args (restore DI as args pointer).
  57                          ; push   di               ; arg ptr (unused)
  8B 47 02                    ; mov    ax, [bx+2]
  89 FE                       ; mov    si, di           ; SI := args
  FF D0                       ; call   ax
  5F                          ; pop    di
  E9 @rel16:shell_loop

; ############################################################################
; ##  Command handlers (all take SI = pointer to arg-string, may be empty)   ##
; ############################################################################

cmd_help:
  BE @abs16:msg_help
  E8 @rel16:puts
  C3

cmd_echo:
  ; SI already points to args (possibly "").
  E8 @rel16:puts
  BE @abs16:crlf
  E8 @rel16:puts
  C3

cmd_clear:
  B4 00                       ; mov    ah, 0
  B0 03                       ; mov    al, 3            ; 80x25 16-colour text
  CD 10                       ; int    0x10             ; resets cursor too
  C3

cmd_ver:
  BE @abs16:msg_ver
  E8 @rel16:puts
  C3

cmd_mem:
  BE @abs16:msg_mem_pre
  E8 @rel16:puts
  CD 12                       ; int    0x12 -> AX = KiB of low memory
  E8 @rel16:hex16
  BE @abs16:msg_mem_suf
  E8 @rel16:puts
  C3

cmd_uptime:
  BE @abs16:msg_uptime_pre
  E8 @rel16:puts
  ; BIOS tick counter at 0040:006C (DWORD).  ~18.2 Hz.
  B8 40 00                    ; mov    ax, 0x0040
  8E C0                       ; mov    es, ax
  26 8B 06 6C 00              ; mov    ax, [es:0x006C]  ; low word of ticks
  E8 @rel16:hex16
  31 C0                       ; xor    ax, ax           ; restore es=0
  8E C0
  BE @abs16:msg_uptime_suf
  E8 @rel16:puts
  C3

cmd_reboot:
  ; Jump to the BIOS reset vector.
  EA 00 00 FF FF              ; jmp far 0xFFFF:0x0000

cmd_halt:
  BE @abs16:msg_halt
  E8 @rel16:puts
cmd_halt_l:
  F4
  EB @rel8:cmd_halt_l

cmd_logout:
  E9 @rel16:login_loop

cmd_pci:
  BE @abs16:pci_hdr
  E8 @rel16:puts
  31 DB                       ; xor    bx, bx           ; device = 0
pci_lp:
  66 B8 00 00 00 80           ; mov    eax, 0x80000000
  89 D8                       ; mov    ax, bx
  C1 E0 0B                    ; shl    ax, 11
  BA F8 0C                    ; mov    dx, 0x0CF8
  66 EF                       ; out    dx, eax
  BA FC 0C                    ; mov    dx, 0x0CFC
  66 ED                       ; in     eax, dx
  3D FF FF                    ; cmp    ax, 0xFFFF
  74 @rel8:pci_sk
  66 50                       ; push   eax
  BE @abs16:pci_row
  E8 @rel16:puts
  88 D8                       ; mov    al, bl
  E8 @rel16:hex8
  BE @abs16:pci_mid
  E8 @rel16:puts
  66 58                       ; pop    eax
  66 50                       ; push   eax
  E8 @rel16:hex16
  BE @abs16:colon
  E8 @rel16:puts
  66 58                       ; pop    eax
  66 C1 E8 10                 ; shr    eax, 16
  E8 @rel16:hex16
  BE @abs16:crlf
  E8 @rel16:puts
pci_sk:
  43                          ; inc    bx
  83 FB 20                    ; cmp    bx, 32
  75 @rel8:pci_lp
  C3

; ############################################################################
; ##  Library routines                                                        ##
; ############################################################################

; puts: print DS:SI asciz (preserves BX).
puts:
  53
puts_lb:
  AC
  08 C0
  74 @rel8:puts_end
  B4 0E
  BB 07 00
  CD 10
  EB @rel8:puts_lb
puts_end:
  5B
  C3

; gets: line input to ES:DI, echoed, CR-terminated.  Supports BS (0x08).
;       Writes NUL terminator then prints CRLF.
gets:
  53
  52                          ; push   dx
  89 FA                       ; mov    dx, di           ; remember start
gets_lp:
  B4 00
  CD 16                       ; AL = ASCII, AH = scancode
  3C 0D
  74 @rel8:gets_cr
  3C 08                       ; BS?
  75 @rel8:gets_store
  ; backspace: do nothing if at start.
  39 D7                       ; cmp    di, dx
  74 @rel8:gets_lp
  4F                          ; dec    di
  ; erase: BS, space, BS
  B4 0E
  B0 08
  BB 07 00
  CD 10
  B0 20
  CD 10
  B0 08
  CD 10
  EB @rel8:gets_lp
gets_store:
  AA                          ; stosb
  B4 0E
  BB 07 00
  CD 10
  EB @rel8:gets_lp
gets_cr:
  30 C0
  AA                          ; NUL terminator
  B4 0E
  B0 0D
  BB 07 00
  CD 10
  B4 0E
  B0 0A
  CD 10
  5A                          ; pop dx
  5B
  C3

; strcmp: DS:SI vs DS:DI asciz.  AL=0 equal, AL=1 differ.
strcmp:
sc_lp:
  AC
  3A 05
  75 @rel8:sc_ne
  47
  08 C0
  75 @rel8:sc_lp
  30 C0
  C3
sc_ne:
  B0 01
  C3

; streq_word: compare the "word" at DS:DI (terminated by NUL) against asciz
;             at DS:SI (the canonical name).  AL=0 if they match, AL=1 else.
streq_word:
sw_lp:
  AC                          ; AL = name[i]
  08 C0
  74 @rel8:sw_name_end
  3A 05                       ; cmp    al, [di]
  75 @rel8:sw_ne
  47
  EB @rel8:sw_lp
sw_name_end:
  ; name ended.  Input must also have ended (byte at DI == 0).
  80 3D 00                    ; cmp    byte [di], 0
  75 @rel8:sw_ne
  30 C0
  C3
sw_ne:
  B0 01
  C3

; hex_nib / hex8 / hex16: print numbers in hex.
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

hex8:
  50
  C0 E8 04
  24 0F
  E8 @rel16:hex_nib
  58
  24 0F
  E8 @rel16:hex_nib
  C3

hex16:
  50
  88 E0
  E8 @rel16:hex8
  58
  E8 @rel16:hex8
  C3

; ############################################################################
; ##  Data                                                                    ##
; ############################################################################

banner:
  .string "\r\nglowieStopper v0.2  tsh (tiny shell)\r\n"
  .byte 0
pw_prompt:
  .string "password: "
  .byte 0
expected_pw:
  .string "glowie"
  .byte 0
msg_welcome:
  .string "\r\nWelcome.  Type 'help'.\r\n"
  .byte 0
msg_denied:
  .string "\r\ndenied.\r\n"
  .byte 0
prompt:
  .string "tsh$ "
  .byte 0
msg_unknown:
  .string "unknown command\r\n"
  .byte 0
msg_help:
  .string "commands:\r\n"
  .string "  help    echo    clear   ver     uptime\r\n"
  .string "  mem     pci     reboot  halt    logout\r\n"
  .byte 0
msg_ver:
  .string "glowieStopper v0.2\r\n"
  .byte 0
msg_mem_pre:
  .string "low mem: 0x"
  .byte 0
msg_mem_suf:
  .string " KiB\r\n"
  .byte 0
msg_uptime_pre:
  .string "ticks (low16): 0x"
  .byte 0
msg_uptime_suf:
  .string "\r\n"
  .byte 0
msg_halt:
  .string "halted.\r\n"
  .byte 0
pci_hdr:
  .string "PCI bus 0:\r\n"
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

; Command dispatch table: name_ptr(2), handler_ptr(2), terminated by 0 name.
cmd_table:
  @abs16:cmd_name_help    @abs16:cmd_help
  @abs16:cmd_name_echo    @abs16:cmd_echo
  @abs16:cmd_name_clear   @abs16:cmd_clear
  @abs16:cmd_name_cls     @abs16:cmd_clear
  @abs16:cmd_name_ver     @abs16:cmd_ver
  @abs16:cmd_name_uptime  @abs16:cmd_uptime
  @abs16:cmd_name_mem     @abs16:cmd_mem
  @abs16:cmd_name_pci     @abs16:cmd_pci
  @abs16:cmd_name_reboot  @abs16:cmd_reboot
  @abs16:cmd_name_halt    @abs16:cmd_halt
  @abs16:cmd_name_logout  @abs16:cmd_logout
  .skip 4                     ; null terminator entry

cmd_name_help:    .string "help"    .byte 0
cmd_name_echo:    .string "echo"    .byte 0
cmd_name_clear:   .string "clear"   .byte 0
cmd_name_cls:     .string "cls"     .byte 0
cmd_name_ver:     .string "ver"     .byte 0
cmd_name_uptime:  .string "uptime"  .byte 0
cmd_name_mem:     .string "mem"     .byte 0
cmd_name_pci:     .string "pci"     .byte 0
cmd_name_reboot:  .string "reboot"  .byte 0
cmd_name_halt:    .string "halt"    .byte 0
cmd_name_logout:  .string "logout"  .byte 0

; Pad to an 8-sector image (4096 bytes).  Stage 1 reads 7 sectors.
.org 0x8C00
