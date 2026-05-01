; =============================================================================
; glowieStopper Kernel — Context Switch (Assembly)
; =============================================================================
; void context_switch(CPUContext* old, CPUContext* new)
;
; Saves callee-saved registers to old context, restores from new context.
; This follows the System V AMD64 calling convention.
;
; CPUContext layout (7 x 8 = 56 bytes):
;   +0x00: r15
;   +0x08: r14
;   +0x10: r13
;   +0x18: r12
;   +0x20: rbp
;   +0x28: rbx
;   +0x30: rip (return address)
; =============================================================================

[BITS 64]

global context_switch
context_switch:
    ; RDI = pointer to old CPUContext
    ; RSI = pointer to new CPUContext

    ; Save callee-saved registers to old context
    mov     [rdi + 0x00], r15
    mov     [rdi + 0x08], r14
    mov     [rdi + 0x10], r13
    mov     [rdi + 0x18], r12
    mov     [rdi + 0x20], rbp
    mov     [rdi + 0x28], rbx

    ; Save return address (the address after the call instruction)
    ; It's on the stack at [RSP] since we were called with CALL
    mov     rax, [rsp]
    mov     [rdi + 0x30], rax

    ; Save stack pointer (we'll need it to "return" later)
    mov     [rdi + 0x38], rsp

    ; --- Now restore the new context ---

    ; Restore stack pointer
    mov     rsp, [rsi + 0x38]

    ; Restore callee-saved registers
    mov     r15, [rsi + 0x00]
    mov     r14, [rsi + 0x08]
    mov     r13, [rsi + 0x10]
    mov     r12, [rsi + 0x18]
    mov     rbp, [rsi + 0x20]
    mov     rbx, [rsi + 0x28]

    ; Jump to the new process's saved RIP
    ; (For a newly created process, this is the entry point;
    ;  for a resumed process, this is the return address from its last switch)
    jmp     [rsi + 0x30]
