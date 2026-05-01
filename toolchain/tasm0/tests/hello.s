; =============================================================================
; hello.s — tasm0 self-test (golden test).
; =============================================================================
; Exercises: labels, hex bytes, @rel8, .string (with \n escape), .byte.
; Expected output in hello.hex.expected.
; =============================================================================

_start:
  48 31 C0               ; xor rax, rax
  48 83 C0 05            ; add rax, 5
  EB @rel8:_start        ; jmp _start  (rel8 = -9 = 0xF7)
end:
  .string "Hi\n"
  .byte 0
