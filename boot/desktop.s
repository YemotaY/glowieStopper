; =============================================================================
; boot/desktop.s  -  glowieStopper v0.3:  shell + env + scripts + TUI IDE
; =============================================================================
; Image layout (on disk, matching in-RAM load addresses):
;
;   file offset   load addr   content
;   ------------  ----------  --------------------------------------------
;   0x0000-0x01FF 0x7C00      Stage 1: MBR, reads 31 sectors to 0x7E00
;   0x0200-0x3FFF 0x7E00      Stage 2: shell, env, scripts, TUI IDE
;
; One `.base 0x7C00` covers both stages because file-offset + 0x7C00 ==
; load-address throughout.
;
; Runtime memory map (all segments = 0, data segment = 0):
;   0x0500   input buffer       (64 bytes, hardened/bounded)
;   0x0600   env store          (2 KiB: 32 slots × 64 B, "KEY\0VAL\0")
;   0x0E00   user script buffer (2 KiB: editable in the IDE, runnable via `run`)
;   0x1600   login-attempts counter (1 byte)
;   0x7C00   stack top
;   0xB800   VGA text-mode frame buffer (seg base; IDE writes here directly)
;
; Commands (shell):
;   help    ver     clear   echo    mem     uptime  date    pci
;   set K=V | set K V   get K   unset K   env
;   run [user|hello|sys] script_name (default: user)
;   ide     reboot  halt    logout
;
; IDE:
;   Full-screen TUI.  Top bar (dark blue, title), text area (white on blue,
;   80×22), bottom bar (dark blue, key legend).  Keys:
;     printable   insert
;     BS          delete back
;     ENTER       newline (CRLF stored as 0x0A)
;     F2          save edited text into the user script buffer
;     F5          run the currently-edited text line by line as shell commands
;     F10         exit IDE, return to shell
;
; Hardening:
;   - gets() accepts at most 62 chars; extra keystrokes are beep-and-ignored.
;   - Login attempts are limited to 3.  After that, the machine halts.
;   - The input buffer is zeroed after every password comparison.
;   - The env store, script buffer and login counter are zeroed at boot.
;
; Build:  ./tbuild.sh boot/desktop.s build/desktop.img
; Boot:   qemu-system-x86_64 -drive file=build/desktop.img,format=raw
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

  88 16 @abs16:boot_drive     ; mov    [boot_drive], dl

  ; Read 31 sectors starting at LBA 1, CHS (cyl=0,head=0,sec=2..32).
  ; A single `int 0x13 AH=02` call handles a whole track on standard
  ; geometry (63 sectors/track on QEMU), so this fits in one call.
  B4 02                       ; mov    ah, 0x02
  B0 1F                       ; mov    al, 31
  B5 00                       ; mov    ch, 0
  B1 02                       ; mov    cl, 2
  B6 00                       ; mov    dh, 0
  8A 16 @abs16:boot_drive     ; mov    dl, [boot_drive]
  BB 00 7E                    ; mov    bx, 0x7E00
  CD 13                       ; int    0x13
  72 @rel8:disk_err           ; jc     disk_err

  E9 @rel16:stage2_entry

disk_err:
  BE @abs16:err_disk
s1_puts_lp:
  AC
  08 C0
  74 @rel8:s1_halt
  B4 0E
  BB 07 00
  CD 10
  EB @rel8:s1_puts_lp
s1_halt:
  F4
  EB @rel8:s1_halt

err_disk:
  .string "stage1: disk error\r\n"
  .byte 0

boot_drive:
  .byte 0

.org 0x7DFE
55 AA


; ############################################################################
; ##  STAGE 2 -- loaded at 0x7E00                                            ##
; ############################################################################

stage2_entry:
  ; Zero scratch regions: env (2 KiB @ 0x0600), scripts (2 KiB @ 0x0E00),
  ; login counter (1 B @ 0x1600), input buffer (64 B @ 0x0500).
  BF 00 06                    ; mov    di, 0x0600
  B9 00 08                    ; mov    cx, 0x0800        ; 2 KiB env
  31 C0
  F3 AA
  BF 00 0E                    ; mov    di, 0x0E00
  B9 00 08                    ; mov    cx, 0x0800        ; 2 KiB scripts
  F3 AA
  BF 00 16                    ; mov    di, 0x1600
  B9 01 00                    ; mov    cx, 1
  F3 AA
  BF 00 05                    ; mov    di, 0x0500
  B9 40 00                    ; mov    cx, 64
  F3 AA

  BE @abs16:banner
  E8 @rel16:puts

login_loop:
  ; If login_attempts >= 3 → hard halt.
  8A 06 00 16                 ; mov    al, [0x1600]
  3C 03
  73 @rel8:login_lockout      ; jae    login_lockout

  BE @abs16:pw_prompt
  E8 @rel16:puts
  BF 00 05                    ; mov    di, 0x0500
  E8 @rel16:gets

  BE 00 05
  BF @abs16:expected_pw
  E8 @rel16:strcmp
  50                          ; push   ax                (preserve result)
  ; Zero the input buffer on the way out.
  BF 00 05
  B9 40 00
  31 C0
  F3 AA
  58                          ; pop    ax
  08 C0
  75 @rel8:login_bad

  BE @abs16:msg_welcome
  E8 @rel16:puts
  E9 @rel16:shell_loop

login_bad:
  ; Increment attempt counter, print denial.
  FE 06 00 16                 ; inc    byte [0x1600]
  BE @abs16:msg_denied
  E8 @rel16:puts
  E9 @rel16:login_loop

login_lockout:
  BE @abs16:msg_lockout
  E8 @rel16:puts
ll_halt:
  F4
  EB @rel8:ll_halt

; ---- main REPL --------------------------------------------------------------
shell_loop:
  BE @abs16:prompt
  E8 @rel16:puts
  BF 00 05
  E8 @rel16:gets
  ; Empty line?
  80 3E 00 05 00
  74 @rel8:shell_loop
  BE 00 05                    ; mov    si, 0x0500
  E8 @rel16:run_line          ; dispatch one line
  E9 @rel16:shell_loop

; ---- run_line: SI points to a NUL-terminated command line at DS:SI ---------
; Tokenises "cmd args..." (split on first space), dispatches via cmd_table.
; Clobbers AX, BX, CX, DX, SI, DI.
run_line:
  89 F7                       ; mov    di, si
rl_scan:
  8A 05
  08 C0
  74 @rel8:rl_done_no_args
  3C 20
  74 @rel8:rl_space
  47
  EB @rel8:rl_scan
rl_space:
  C6 05 00
  47
rl_skip:
  8A 05
  3C 20
  75 @rel8:rl_done
  47
  EB @rel8:rl_skip
rl_done_no_args:
rl_done:
  ; SI = canonical cmd word @ 0x0500 ; DI = args pointer.
  BB @abs16:cmd_table
rl_disp:
  8B 07
  09 C0
  74 @rel8:rl_unknown
  89 C6
  57
  56
  BF 00 05
  E8 @rel16:streq_word
  5E
  5F
  08 C0
  74 @rel8:rl_hit
  83 C3 04
  EB @rel8:rl_disp
rl_unknown:
  BE @abs16:msg_unknown
  E8 @rel16:puts
  C3
rl_hit:
  8B 47 02
  89 FE                       ; SI = args pointer
  FF D0                       ; call   handler
  C3

; ############################################################################
; ##  Command handlers                                                        ##
; ############################################################################

cmd_help:
  BE @abs16:msg_help
  E8 @rel16:puts
  C3

cmd_echo:
  E8 @rel16:puts
  BE @abs16:crlf
  E8 @rel16:puts
  C3

cmd_clear:
  B4 00
  B0 03
  CD 10
  C3

cmd_ver:
  BE @abs16:msg_ver
  E8 @rel16:puts
  C3

cmd_mem:
  BE @abs16:msg_mem_pre
  E8 @rel16:puts
  CD 12
  E8 @rel16:hex16
  BE @abs16:msg_mem_suf
  E8 @rel16:puts
  C3

cmd_uptime:
  BE @abs16:msg_uptime_pre
  E8 @rel16:puts
  B8 40 00
  8E C0
  26 8B 06 6C 00
  E8 @rel16:hex16
  31 C0
  8E C0
  BE @abs16:msg_uptime_suf
  E8 @rel16:puts
  C3

; cmd_date: read CMOS hours (0x04), minutes (0x02), seconds (0x00) as BCD.
cmd_date:
  B0 04                       ; hours
  E8 @rel16:cmos_read
  E8 @rel16:print_bcd
  BE @abs16:colon
  E8 @rel16:puts
  B0 02                       ; minutes
  E8 @rel16:cmos_read
  E8 @rel16:print_bcd
  BE @abs16:colon
  E8 @rel16:puts
  B0 00                       ; seconds
  E8 @rel16:cmos_read
  E8 @rel16:print_bcd
  BE @abs16:crlf
  E8 @rel16:puts
  C3

; cmos_read: AL = register, returns AL = value.  Disables NMI-gating bit.
cmos_read:
  24 7F                       ; and    al, 0x7F
  E6 70                       ; out    0x70, al
  90
  E4 71                       ; in     al, 0x71
  C3

; print_bcd: print AL as two decimal digits (both BCD nibbles).
print_bcd:
  50
  C0 E8 04
  24 0F
  04 30
  B4 0E
  BB 07 00
  CD 10
  58
  50
  24 0F
  04 30
  B4 0E
  BB 07 00
  CD 10
  58
  C3

cmd_pci:
  BE @abs16:pci_hdr
  E8 @rel16:puts
  31 DB
pci_lp:
  66 B8 00 00 00 80
  89 D8
  C1 E0 0B
  BA F8 0C
  66 EF
  BA FC 0C
  66 ED
  3D FF FF
  74 @rel8:pci_sk
  66 50
  BE @abs16:pci_row
  E8 @rel16:puts
  88 D8
  E8 @rel16:hex8
  BE @abs16:pci_mid
  E8 @rel16:puts
  66 58
  66 50
  E8 @rel16:hex16
  BE @abs16:colon
  E8 @rel16:puts
  66 58
  66 C1 E8 10
  E8 @rel16:hex16
  BE @abs16:crlf
  E8 @rel16:puts
pci_sk:
  43
  83 FB 20
  75 @rel8:pci_lp
  C3

cmd_reboot:
  EA 00 00 FF FF

cmd_halt:
  BE @abs16:msg_halt
  E8 @rel16:puts
ch_l:
  F4
  EB @rel8:ch_l

cmd_logout:
  E9 @rel16:login_loop

; ---- env commands ----------------------------------------------------------
; env layout: 32 slots × 64 bytes at 0x0600.
;   slot empty: slot[0] == 0.
;   slot used:  "KEY\0VAL\0...".
; We never move slots around; unset just zeroes the first byte.

; cmd_env: list all non-empty slots as "KEY=VAL".
cmd_env:
  BB 00 06                    ; mov    bx, 0x0600
  B9 20 00                    ; mov    cx, 32
ce_lp:
  80 3F 00                    ; cmp    byte [bx], 0
  74 @rel8:ce_skip
  89 DE                       ; mov    si, bx
  E8 @rel16:puts              ; KEY
  BE @abs16:eq
  E8 @rel16:puts
  89 DE
  E8 @rel16:strskip           ; SI -> byte after KEY's NUL (= VAL)
  E8 @rel16:puts              ; VAL
  BE @abs16:crlf
  E8 @rel16:puts
ce_skip:
  81 C3 40 00                 ; add    bx, 64
  E2 @rel8:ce_lp
  C3

; cmd_set: "set KEY VAL" or "set KEY=VAL".  SI points to args.
cmd_set:
  ; Normalise: the first '=' or ' ' after the key becomes NUL; then VAL
  ; starts at the byte after.  Re-use 0x0540 as a workspace; the input
  ; buffer at 0x0500 already contains the full line minus "set " so we
  ; just edit in place.
  89 F3                       ; mov    bx, si        ; BX = KEY start
cs_find_eq:
  8A 05
  08 C0
  74 @rel8:cs_no_val          ; KEY only, no value
  3C 3D                       ; '='
  74 @rel8:cs_split
  3C 20                       ; ' '
  74 @rel8:cs_split
  47
  EB @rel8:cs_find_eq
cs_split:
  C6 05 00
  47
  89 FE                       ; SI = VAL start
  ; Skip any leading spaces in VAL.
cs_ltrim:
  8A 04
  3C 20
  75 @rel8:cs_store
  47
  EB @rel8:cs_ltrim
cs_store:
  89 F2                       ; mov    dx, si        ; DX = VAL pointer
  ; env_find_or_alloc rebuilds BX internally, so save/restore KEY ptr.
  89 DE                       ; mov    si, bx
  53                          ; push   bx
  E8 @rel16:env_find_or_alloc ; returns DI = slot, AL = 0 ok / 1 full
  5B                          ; pop    bx            ; BX = KEY
  08 C0
  75 @rel8:cs_full
  ; Copy KEY\0 to [DI], then VAL\0 after.
  89 DE                       ; mov    si, bx
  E8 @rel16:strcpy            ; advances DI past NUL
  89 D6                       ; mov    si, dx
  E8 @rel16:strcpy
  C3
cs_no_val:
  BE @abs16:msg_set_usage
  E8 @rel16:puts
  C3
cs_full:
  BE @abs16:msg_env_full
  E8 @rel16:puts
  C3

; cmd_get: print value of args-as-key.
cmd_get:
  E8 @rel16:env_lookup        ; SI=KEY in; DI=value ptr out, AL=0 ok / 1 miss
  08 C0
  75 @rel8:cg_miss
  89 FE                       ; mov    si, di
  E8 @rel16:puts
  BE @abs16:crlf
  E8 @rel16:puts
  C3
cg_miss:
  BE @abs16:msg_not_set
  E8 @rel16:puts
  C3

; cmd_unset: zero the first byte of the slot whose key matches args.
cmd_unset:
  E8 @rel16:env_find_slot     ; SI=KEY in; returns DI=slot start, AL=0 if found
  08 C0
  75 @rel8:cu_miss
  C6 05 00
  C3
cu_miss:
  BE @abs16:msg_not_set
  E8 @rel16:puts
  C3

; env_find_slot: find the slot whose KEY == DS:SI (NUL-terminated).
;   In:  SI = key
;   Out: AL = 0 found / 1 not found; if found, DI = slot base
env_find_slot:
  52                          ; push   dx
  51                          ; push   cx
  53                          ; push   bx
  56                          ; push   si
  BB 00 06
  B9 20 00
efs_lp:
  80 3F 00
  74 @rel8:efs_next
  89 DF                       ; mov    di, bx
  E8 @rel16:streq_strict      ; DS:SI vs DS:DI exact match, AL=0 equal
  08 C0
  74 @rel8:efs_hit
  5E
  56
efs_next:
  81 C3 40 00
  E2 @rel8:efs_lp
  ; not found
  5E
  5B
  59
  5A
  B0 01
  C3
efs_hit:
  ; streq_strict clobbered DI; restore it to the slot base before returning,
  ; because env_lookup depends on DI pointing at KEY.
  89 DF                       ; mov    di, bx
  5E
  5B
  59
  5A
  30 C0
  C3

; env_lookup: like env_find_slot but returns DI = value pointer.
env_lookup:
  E8 @rel16:env_find_slot
  08 C0
  75 @rel8:el_miss
  ; DI -> KEY; walk past NUL to VAL.
  89 FE
  E8 @rel16:strskip
  89 F7
  30 C0
  C3
el_miss:
  B0 01
  C3

; env_find_or_alloc: find slot for KEY at DS:SI, else first empty.
;   Out: AL = 0 if ok, 1 if table is full.  DI = slot base.
env_find_or_alloc:
  E8 @rel16:env_find_slot
  08 C0
  74 @rel8:efa_ok             ; found existing
  ; Scan for first empty slot.
  BB 00 06
  B9 20 00
efa_scan:
  80 3F 00
  74 @rel8:efa_empty
  81 C3 40 00
  E2 @rel8:efa_scan
  B0 01
  C3
efa_empty:
  89 DF
  30 C0
  C3
efa_ok:
  30 C0
  C3

; ---- script command --------------------------------------------------------
; run [name]    — name defaults to "user"; "hello" is a built-in demo.
; Interprets the buffer line-by-line, feeding each line to run_line.

cmd_run:
  ; If args string empty → default to "user".
  80 3C 00                    ; cmp    byte [si], 0
  75 @rel8:run_named
  BE @abs16:name_user
run_named:
  ; SI = script name.  Preserve SI/DI across each streq_strict probe
  ; because lodsb/inc-di inside mutate both registers.
  56
  57
  BF @abs16:name_user
  E8 @rel16:streq_strict
  5F
  5E
  08 C0
  74 @rel8:run_user
  56
  57
  BF @abs16:name_hello
  E8 @rel16:streq_strict
  5F
  5E
  08 C0
  74 @rel8:run_hello
  BE @abs16:msg_noscript
  E8 @rel16:puts
  C3
run_user:
  BE 00 0E                    ; mov    si, 0x0E00
  E8 @rel16:run_buffer
  C3
run_hello:
  BE @abs16:script_hello
  E8 @rel16:run_buffer
  C3

; run_buffer: execute each LF-terminated line in [DS:SI...] as a shell line.
; An empty byte (0) stops execution.  Max line length 62.
run_buffer:
rb_next:
  8A 04
  08 C0
  74 @rel8:rb_done
  ; Copy one line (up to LF or NUL) into 0x0500, NUL-terminate.
  BF 00 05
  B9 3E 00                    ; 62 max
rb_copy:
  8A 04
  08 C0
  74 @rel8:rb_eol
  3C 0A
  74 @rel8:rb_advance
  88 05
  46
  47
  E2 @rel8:rb_copy
rb_advance:
  46                          ; skip LF
rb_eol:
  C6 05 00                    ; NUL-terminate in buf
  ; Dispatch this line if non-empty.
  80 3E 00 05 00
  74 @rel8:rb_next
  56
  BE @abs16:script_prompt
  E8 @rel16:puts
  BE 00 05
  E8 @rel16:puts
  BE @abs16:crlf
  E8 @rel16:puts
  BE 00 05
  E8 @rel16:run_line
  5E
  EB @rel8:rb_next
rb_done:
  C3

; ############################################################################
; ##  TUI IDE                                                                 ##
; ############################################################################
; VGA text-mode direct writes to segment 0xB800.  Screen is 80×25 cells of
; 2 bytes each: low byte = char, high byte = attribute.
;
; Attribute nibbles:  high = bg colour, low = fg colour.
;   0x1F = blue bg, white fg          (text area)
;   0x70 = grey bg, black fg          (title / status bars)
;
; Edit buffer: 0x1000..0x17FF (2 KiB).  Cursor index (word) at 0x1800.

cmd_ide:
  ; Zero edit buffer + cursor counter.
  BF 00 10
  B9 00 08
  31 C0
  F3 AA
  BF 00 18
  B9 02 00
  31 C0
  F3 AA

  E8 @rel16:ide_paint_frame
  E8 @rel16:ide_status_default
  E8 @rel16:ide_set_cursor

ide_loop:
  B4 00
  CD 16                       ; AL=ASCII, AH=scancode
  ; F10 = scancode 0x44, AL=0
  80 FC 44
  74 @rel8:ide_quit
  ; F2  = scancode 0x3C, AL=0
  80 FC 3C
  74 @rel8:ide_save
  ; F5  = scancode 0x3F, AL=0
  80 FC 3F
  74 @rel8:ide_run
  ; Backspace = 0x08
  3C 08
  74 @rel8:ide_bs
  ; Enter = 0x0D → store as LF (0x0A) for portability.
  3C 0D
  74 @rel8:ide_enter
  ; Ignore non-printable.
  3C 20
  72 @rel8:ide_loop
  3C 7E
  77 @rel8:ide_loop
  ; Store.
  E8 @rel16:ide_insert
  E9 @rel16:ide_loop

ide_bs:
  E8 @rel16:ide_backspace
  E9 @rel16:ide_loop

ide_enter:
  B0 0A
  E8 @rel16:ide_insert
  E9 @rel16:ide_loop

ide_save:
  ; Copy [0x1000..0x17FF] → [0x0E00..0x15FF] (user script buffer).
  BE 00 10
  BF 00 0E
  B9 00 08
  F3 A4
  BE @abs16:msg_ide_saved
  E8 @rel16:ide_status
  E9 @rel16:ide_loop

ide_run:
  ; Save the buffer first, then render a "running..." status; exit the IDE
  ; and run it, because IDE's VGA memory would get trashed by shell output.
  BE 00 10
  BF 00 0E
  B9 00 08
  F3 A4
  B4 00
  B0 03
  CD 10                       ; mode reset → return to shell text
  BE @abs16:msg_ide_ran
  E8 @rel16:puts
  BE 00 0E
  E8 @rel16:run_buffer
  BE @abs16:msg_ide_done
  E8 @rel16:puts
  C3

ide_quit:
  B4 00
  B0 03
  CD 10
  BE @abs16:msg_ide_quit
  E8 @rel16:puts
  C3

; ide_insert: append AL to the edit buffer at cursor, scroll the view, blit.
ide_insert:
  50
  ; cursor = [0x1800]
  8B 1E 00 18                 ; mov    bx, [0x1800]
  81 FB 00 08
  73 @rel8:ii_full             ; buffer full → ignore
  58
  88 87 00 10                 ; mov    [bx+0x1000], al
  FF 06 00 18
  E8 @rel16:ide_redraw
  C3
ii_full:
  58
  C3

; ide_backspace: decrement cursor if > 0 and zero the byte.
ide_backspace:
  8B 1E 00 18
  09 DB
  74 @rel8:ib_done
  FF 0E 00 18
  8B 1E 00 18
  C6 87 00 10 00
  E8 @rel16:ide_redraw
ib_done:
  C3

; ide_paint_frame: top bar + bottom bar + clear body.
ide_paint_frame:
  ; Set ES = 0xB800.
  B8 00 B8
  8E C0
  ; Fill all 2000 cells with "space, attr=0x1F".
  BF 00 00
  B9 D0 07                    ; 2000
  B8 20 1F                    ; space + blue-bg/white-fg
  F3 AB
  ; Top bar: row 0, 80 cells, attr 0x70 (grey bg / black fg).
  BF 00 00
  B9 50 00
  B8 20 70
  F3 AB
  ; Title text.
  BE @abs16:ide_title
  BF 04 00
  B4 70
  E8 @rel16:ide_draw_str
  ; Bottom bar: row 24, offset = 24*160 = 3840 = 0x0F00.
  BF 00 0F
  B9 50 00
  B8 20 70
  F3 AB
  BE @abs16:ide_legend
  BF 04 0F
  B4 70
  E8 @rel16:ide_draw_str
  ; Restore ES = 0.
  31 C0
  8E C0
  C3

; ide_draw_str: write NUL-terminated string at DS:SI to ES:DI with attr in AH.
ide_draw_str:
  AC
  08 C0
  74 @rel8:ids_done
  26 88 05                    ; mov    [es:di], al
  47
  26 88 25                    ; mov    [es:di], ah   (attribute byte)
  47
  EB @rel8:ide_draw_str
ids_done:
  C3

; ide_status_default / ide_status: write a status line on row 23 (offset 22*160=0x08C0?)
; Actually row 23 is the line just above the bottom bar: row 23 * 160 = 3680 = 0x0E60.
ide_status_default:
  BE @abs16:msg_ide_ready
ide_status:
  ; Clear row 23.
  B8 00 B8
  8E C0
  BF 60 0E
  B9 50 00
  B8 20 1F
  F3 AB
  ; Write status text.
  BF 60 0E
  B4 1F
  E8 @rel16:ide_draw_str
  31 C0
  8E C0
  C3

; ide_redraw: render the edit buffer into rows 1..22 (offsets 160..3680).
;   Row 0 and 23..24 are never touched by the body redraw.
;   Each LF starts a new row; chars wrap at column 80; overflow discards.
ide_redraw:
  B8 00 B8
  8E C0
  ; Clear body rows 1..22 = 22*80 = 1760 cells.
  BF A0 00                    ; DI = 160 (row 1, col 0)
  B9 E0 06                    ; 1760
  B8 20 1F
  F3 AB
  ; Walk the edit buffer, emitting chars into (row, col).
  BE 00 10
  BB 01 00                    ; BX = row (start at 1)
  B9 00 00                    ; CX = col
ir_lp:
  AC
  08 C0
  74 @rel8:ir_done
  3C 0A
  74 @rel8:ir_nl
  ; Compute DI = (row*80 + col)*2.
  E8 @rel16:ide_cell_di
  26 88 05
  47
  26 C6 05 1F                 ; attribute
  41
  83 F9 50
  72 @rel8:ir_lp
ir_nl:
  43
  31 C9
  83 FB 17
  72 @rel8:ir_lp              ; still within rows 1..22
  EB @rel8:ir_done
ir_done:
  31 C0
  8E C0
  E8 @rel16:ide_set_cursor
  C3

; ide_cell_di: DI = (BX*80 + CX) * 2.  Preserves BX, CX; clobbers AX, DI.
ide_cell_di:
  50
  89 D8                       ; mov    ax, bx
  B2 50
  F6 E2                       ; mul    dl  → ax = bx*80
  01 C8                       ; add    ax, cx
  D1 E0                       ; shl    ax, 1
  89 C7
  58
  C3

; ide_set_cursor: position BIOS hardware cursor at end of buffer, on body.
ide_set_cursor:
  ; Walk buffer up to cursor index, tracking row/col.
  BE 00 10
  8B 0E 00 18                 ; cx = cursor index
  BB 01 00                    ; bx = row
  BA 00 00                    ; dx = col
isc_lp:
  E3 @rel8:isc_draw
  AC
  3C 0A
  74 @rel8:isc_nl
  42
  83 FA 50
  72 @rel8:isc_next
  42                          ; (no wrap handling — clamp)
isc_next:
  49
  EB @rel8:isc_lp
isc_nl:
  43
  31 D2
  49
  EB @rel8:isc_lp
isc_draw:
  ; BIOS int 10h AH=02: BH=page, DH=row, DL=col.
  B4 02
  B7 00
  88 DE                       ; mov    dh, bl  (row)
  ; dl already = col
  CD 10
  C3

; ############################################################################
; ##  Library routines                                                        ##
; ############################################################################

; puts: print DS:SI asciz.  Preserves BX.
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

; gets: bounded line input into ES:DI.  Max 62 payload chars, then
; NUL-terminator.  Honors CR, BS.  Over-limit keystrokes are ignored (no beep).
gets:
  53
  52
  51
  89 FA                       ; dx = start
  31 C9                       ; cx = count
gets_lp:
  B4 00
  CD 16
  3C 0D
  74 @rel8:gets_cr
  3C 08
  75 @rel8:gets_try_store
  ; BS
  39 D7
  74 @rel8:gets_lp
  4F
  49
  B4 0E
  B0 08
  BB 07 00
  CD 10
  B0 20
  CD 10
  B0 08
  CD 10
  EB @rel8:gets_lp
gets_try_store:
  83 F9 3E                    ; cmp cx, 62
  73 @rel8:gets_lp            ; full → ignore
  AA
  41
  B4 0E
  BB 07 00
  CD 10
  EB @rel8:gets_lp
gets_cr:
  30 C0
  AA
  B4 0E
  B0 0D
  BB 07 00
  CD 10
  B4 0E
  B0 0A
  CD 10
  59
  5A
  5B
  C3

; strcmp: DS:SI vs DS:DI, cares about NUL on SI side as sentinel.
; AL = 0 equal, 1 differ.  Used for login check.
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

; streq_word: compare name at DS:SI (asciz) to "word" at DS:DI (NUL-terminated,
; space-terminated in practice because tokenizer NUL-terminates).  AL=0 equal.
streq_word:
sw_lp:
  AC
  08 C0
  74 @rel8:sw_name_end
  3A 05
  75 @rel8:sw_ne
  47
  EB @rel8:sw_lp
sw_name_end:
  80 3D 00
  75 @rel8:sw_ne
  30 C0
  C3
sw_ne:
  B0 01
  C3

; streq_strict: full asciz vs asciz, AL=0 equal.
streq_strict:
ss_lp:
  AC
  3A 05
  75 @rel8:ss_ne
  47
  08 C0
  75 @rel8:ss_lp
  30 C0
  C3
ss_ne:
  B0 01
  C3

; strskip: advance SI past its current NUL; returns SI pointing to the byte
; AFTER the NUL.  Used to move from KEY to VAL inside an env slot.
strskip:
sk_lp:
  AC
  08 C0
  75 @rel8:sk_lp
  C3

; strcpy: copy asciz DS:SI to ES:DI, including NUL.  DI ends AFTER the NUL.
strcpy:
scp_lp:
  AC
  AA
  08 C0
  75 @rel8:scp_lp
  C3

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
  .string "\r\nglowieStopper v0.3  desktop (shell + env + scripts + IDE)\r\n"
  .byte 0
pw_prompt:
  .string "password: "
  .byte 0
expected_pw:
  .string "glowie"
  .byte 0
msg_welcome:
  .string "\r\nWelcome.  Type 'help'.  Try 'ide' for the editor.\r\n"
  .byte 0
msg_denied:
  .string "\r\ndenied.\r\n"
  .byte 0
msg_lockout:
  .string "\r\n** too many failed attempts -- halted **\r\n"
  .byte 0
prompt:
  .string "tsh$ "
  .byte 0
msg_unknown:
  .string "unknown command\r\n"
  .byte 0
msg_help:
  .string "commands:\r\n"
  .string "  help    ver     clear   echo    mem     uptime  date    pci\r\n"
  .string "  set K V / set K=V       get K   unset K env\r\n"
  .string "  run [user|hello]        ide     reboot  halt    logout\r\n"
  .byte 0
msg_ver:
  .string "glowieStopper v0.3\r\n"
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
msg_set_usage:
  .string "usage: set KEY VAL\r\n"
  .byte 0
msg_env_full:
  .string "env table full\r\n"
  .byte 0
msg_not_set:
  .string "(not set)\r\n"
  .byte 0
msg_noscript:
  .string "no such script\r\n"
  .byte 0
msg_ide_ready:
  .string "ready. F2=save F5=run F10=quit"
  .byte 0
msg_ide_saved:
  .string "saved to 'user' script"
  .byte 0
msg_ide_ran:
  .string "\r\n--- running edited script ---\r\n"
  .byte 0
msg_ide_done:
  .string "--- script done ---\r\n"
  .byte 0
msg_ide_quit:
  .string "(IDE exited)\r\n"
  .byte 0
ide_title:
  .string "glowieStopper IDE v0.3  --  edit, then F5 to run"
  .byte 0
ide_legend:
  .string " F2=save  F5=run  F10=quit "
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
eq:
  .string "="
  .byte 0
crlf:
  .string "\r\n"
  .byte 0
script_prompt:
  .string "(run) "
  .byte 0
name_user:
  .string "user"
  .byte 0
name_hello:
  .string "hello"
  .byte 0

; The built-in "hello" script: a few lines of shell commands separated by LF.
script_hello:
  .string "echo glowieStopper says hello\n"
  .string "ver\n"
  .string "mem\n"
  .string "pci\n"
  .byte 0

; Command dispatch table.
cmd_table:
  @abs16:cmd_name_help    @abs16:cmd_help
  @abs16:cmd_name_ver     @abs16:cmd_ver
  @abs16:cmd_name_clear   @abs16:cmd_clear
  @abs16:cmd_name_cls     @abs16:cmd_clear
  @abs16:cmd_name_echo    @abs16:cmd_echo
  @abs16:cmd_name_mem     @abs16:cmd_mem
  @abs16:cmd_name_uptime  @abs16:cmd_uptime
  @abs16:cmd_name_date    @abs16:cmd_date
  @abs16:cmd_name_pci     @abs16:cmd_pci
  @abs16:cmd_name_set     @abs16:cmd_set
  @abs16:cmd_name_get     @abs16:cmd_get
  @abs16:cmd_name_unset   @abs16:cmd_unset
  @abs16:cmd_name_env     @abs16:cmd_env
  @abs16:cmd_name_run     @abs16:cmd_run
  @abs16:cmd_name_ide     @abs16:cmd_ide
  @abs16:cmd_name_reboot  @abs16:cmd_reboot
  @abs16:cmd_name_halt    @abs16:cmd_halt
  @abs16:cmd_name_logout  @abs16:cmd_logout
  .skip 4

cmd_name_help:    .string "help"    .byte 0
cmd_name_ver:     .string "ver"     .byte 0
cmd_name_clear:   .string "clear"   .byte 0
cmd_name_cls:     .string "cls"     .byte 0
cmd_name_echo:    .string "echo"    .byte 0
cmd_name_mem:     .string "mem"     .byte 0
cmd_name_uptime:  .string "uptime"  .byte 0
cmd_name_date:    .string "date"    .byte 0
cmd_name_pci:     .string "pci"     .byte 0
cmd_name_set:     .string "set"     .byte 0
cmd_name_get:     .string "get"     .byte 0
cmd_name_unset:   .string "unset"   .byte 0
cmd_name_env:     .string "env"     .byte 0
cmd_name_run:     .string "run"     .byte 0
cmd_name_ide:     .string "ide"     .byte 0
cmd_name_reboot:  .string "reboot"  .byte 0
cmd_name_halt:    .string "halt"    .byte 0
cmd_name_logout:  .string "logout"  .byte 0

; Pad to a 32-sector image (0x4000 = 16 KiB).
.org 0xBC00
