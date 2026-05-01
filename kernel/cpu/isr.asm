; =============================================================================
; glowieStopper Kernel — ISR Assembly Stubs
; =============================================================================
; These stubs save all registers, push the interrupt number, and call the
; tLang interrupt handler. Each exception either pushes an error code
; (done by CPU) or we push a dummy 0 for consistency.
; =============================================================================

[BITS 64]

extern interrupt_handler

; =============================================================================
; Macro for ISR without error code (CPU doesn't push one)
; =============================================================================
%macro ISR_NOERRCODE 1
global isr%1
isr%1:
    push    qword 0             ; Dummy error code
    push    qword %1            ; Interrupt number
    jmp     isr_common_stub
%endmacro

; =============================================================================
; Macro for ISR with error code (CPU pushes it automatically)
; =============================================================================
%macro ISR_ERRCODE 1
global isr%1
isr%1:
    push    qword %1            ; Interrupt number (error code already on stack)
    jmp     isr_common_stub
%endmacro

; =============================================================================
; Macro for IRQ (hardware interrupts, remapped to 32+)
; =============================================================================
%macro IRQ 2
global irq%1
irq%1:
    push    qword 0             ; Dummy error code
    push    qword %2            ; Interrupt number (32 + IRQ#)
    jmp     isr_common_stub
%endmacro

; =============================================================================
; CPU Exceptions (0-31)
; =============================================================================
ISR_NOERRCODE 0     ; Division By Zero
ISR_NOERRCODE 1     ; Debug
ISR_NOERRCODE 2     ; NMI
ISR_NOERRCODE 3     ; Breakpoint
ISR_NOERRCODE 4     ; Overflow
ISR_NOERRCODE 5     ; Bound Range Exceeded
ISR_NOERRCODE 6     ; Invalid Opcode
ISR_NOERRCODE 7     ; Device Not Available
ISR_ERRCODE   8     ; Double Fault
ISR_NOERRCODE 9     ; Coprocessor Segment Overrun
ISR_ERRCODE   10    ; Invalid TSS
ISR_ERRCODE   11    ; Segment Not Present
ISR_ERRCODE   12    ; Stack-Segment Fault
ISR_ERRCODE   13    ; General Protection Fault
ISR_ERRCODE   14    ; Page Fault
ISR_NOERRCODE 15    ; Reserved
ISR_NOERRCODE 16    ; x87 FP Exception
ISR_ERRCODE   17    ; Alignment Check
ISR_NOERRCODE 18    ; Machine Check
ISR_NOERRCODE 19    ; SIMD FP Exception
ISR_NOERRCODE 20    ; Virtualization Exception
ISR_ERRCODE   21    ; Control Protection Exception
ISR_NOERRCODE 22
ISR_NOERRCODE 23
ISR_NOERRCODE 24
ISR_NOERRCODE 25
ISR_NOERRCODE 26
ISR_NOERRCODE 27
ISR_NOERRCODE 28
ISR_NOERRCODE 29
ISR_NOERRCODE 30
ISR_NOERRCODE 31

; =============================================================================
; Hardware IRQs (remapped to 32-47)
; =============================================================================
IRQ 0,  32          ; PIT Timer
IRQ 1,  33          ; Keyboard
IRQ 2,  34          ; Cascade
IRQ 3,  35          ; COM2
IRQ 4,  36          ; COM1
IRQ 5,  37
IRQ 6,  38          ; Floppy
IRQ 7,  39
IRQ 8,  40          ; RTC
IRQ 9,  41
IRQ 10, 42
IRQ 11, 43
IRQ 12, 44          ; Mouse
IRQ 13, 45
IRQ 14, 46          ; ATA Primary
IRQ 15, 47          ; ATA Secondary

; =============================================================================
; System Call (INT 0x80)
; =============================================================================
global isr128
isr128:
    push    qword 0             ; Dummy error code
    push    qword 128           ; Interrupt number
    jmp     isr_common_stub

; =============================================================================
; Common ISR Stub
; =============================================================================
; Stack at entry:
;   [RSP+40] SS
;   [RSP+32] RSP
;   [RSP+24] RFLAGS
;   [RSP+16] CS
;   [RSP+8]  RIP
;   [RSP+0]  Error code (or dummy)
;   ... we pushed interrupt number above error code
; =============================================================================
isr_common_stub:
    ; Save all general-purpose registers
    push    rax
    push    rbx
    push    rcx
    push    rdx
    push    rsi
    push    rdi
    push    rbp
    push    r8
    push    r9
    push    r10
    push    r11
    push    r12
    push    r13
    push    r14
    push    r15

    ; Pass pointer to InterruptFrame as first argument (RDI)
    mov     rdi, rsp

    ; Align stack to 16 bytes (required by System V ABI)
    mov     rbp, rsp
    and     rsp, ~0xF

    ; Call the tLang interrupt handler
    call    interrupt_handler

    ; Restore stack
    mov     rsp, rbp

    ; Restore all registers
    pop     r15
    pop     r14
    pop     r13
    pop     r12
    pop     r11
    pop     r10
    pop     r9
    pop     r8
    pop     rbp
    pop     rdi
    pop     rsi
    pop     rdx
    pop     rcx
    pop     rbx
    pop     rax

    ; Remove interrupt number and error code from stack
    add     rsp, 16

    ; Return from interrupt
    iretq
