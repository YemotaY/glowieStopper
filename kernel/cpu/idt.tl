// =============================================================================
// glowieStopper Kernel — IDT (Interrupt Descriptor Table)
// =============================================================================
// Sets up the 64-bit IDT with handlers for:
//   - CPU exceptions (0-31)
//   - Hardware IRQs (32-47)
//   - System call (128 / 0x80)
//   - Spurious interrupt (255)
// =============================================================================

module kernel.cpu.idt;

import kernel.drivers.serial;
import kernel.drivers.pic;
import kernel.drivers.keyboard;
import kernel.drivers.pit;
import kernel.main;

// =============================================================================
// IDT Entry (Gate Descriptor) — 16 bytes in 64-bit mode
// =============================================================================
struct IDTEntry {
    offset_low:   u16,     // Offset bits 0-15
    selector:     u16,     // Code segment selector
    ist:          u8,      // Interrupt Stack Table index (bits 0-2)
    type_attr:    u8,      // Type and attributes
    offset_mid:   u16,     // Offset bits 16-31
    offset_high:  u32,     // Offset bits 32-63
    reserved:     u32,     // Must be zero
}

struct IDTPointer {
    limit: u16,
    base:  u64,
}

// =============================================================================
// Interrupt Frame (pushed by CPU + our stubs)
// =============================================================================
pub struct InterruptFrame {
    // Pushed by our ISR stubs
    r15: u64,
    r14: u64,
    r13: u64,
    r12: u64,
    r11: u64,
    r10: u64,
    r9:  u64,
    r8:  u64,
    rbp: u64,
    rdi: u64,
    rsi: u64,
    rdx: u64,
    rcx: u64,
    rbx: u64,
    rax: u64,

    // Interrupt number and error code
    int_no:    u64,
    error_code: u64,

    // Pushed by CPU
    rip:    u64,
    cs:     u64,
    rflags: u64,
    rsp:    u64,
    ss:     u64,
}

// =============================================================================
// Gate Types
// =============================================================================
const GATE_INTERRUPT: u8 = 0x8E;  // Present, DPL=0, 64-bit Interrupt Gate
const GATE_TRAP:      u8 = 0x8F;  // Present, DPL=0, 64-bit Trap Gate
const GATE_USER_INT:  u8 = 0xEE;  // Present, DPL=3, 64-bit Interrupt Gate (for syscall)

const IDT_ENTRIES: usize = 256;
const KERNEL_CS:   u16   = 0x08;

// =============================================================================
// Static Data
// =============================================================================
let mut idt: [IDTEntry; 256];
let mut idt_ptr: IDTPointer;

// Exception names for debugging
const EXCEPTION_NAMES: [*u8; 32] = [
    "Division By Zero",
    "Debug",
    "Non-Maskable Interrupt",
    "Breakpoint",
    "Overflow",
    "Bound Range Exceeded",
    "Invalid Opcode",
    "Device Not Available",
    "Double Fault",
    "Coprocessor Segment Overrun",
    "Invalid TSS",
    "Segment Not Present",
    "Stack-Segment Fault",
    "General Protection Fault",
    "Page Fault",
    "Reserved",
    "x87 Floating-Point Exception",
    "Alignment Check",
    "Machine Check",
    "SIMD Floating-Point Exception",
    "Virtualization Exception",
    "Control Protection Exception",
    "Reserved", "Reserved", "Reserved", "Reserved",
    "Reserved", "Reserved",
    "Hypervisor Injection Exception",
    "VMM Communication Exception",
    "Security Exception",
    "Reserved",
];

// =============================================================================
// IDT Entry Setup
// =============================================================================
fn set_gate(index: usize, handler: u64, selector: u16, type_attr: u8, ist: u8) -> void {
    idt[index].offset_low  = cast(u16, handler & 0xFFFF);
    idt[index].selector    = selector;
    idt[index].ist         = ist & 0x07;
    idt[index].type_attr   = type_attr;
    idt[index].offset_mid  = cast(u16, (handler >> 16) & 0xFFFF);
    idt[index].offset_high = cast(u32, (handler >> 32) & 0xFFFFFFFF);
    idt[index].reserved    = 0;
}

// =============================================================================
// External ISR stubs (defined in isr.asm)
// =============================================================================
extern fn isr0()  -> void;
extern fn isr1()  -> void;
extern fn isr2()  -> void;
extern fn isr3()  -> void;
extern fn isr4()  -> void;
extern fn isr5()  -> void;
extern fn isr6()  -> void;
extern fn isr7()  -> void;
extern fn isr8()  -> void;
extern fn isr9()  -> void;
extern fn isr10() -> void;
extern fn isr11() -> void;
extern fn isr12() -> void;
extern fn isr13() -> void;
extern fn isr14() -> void;
extern fn isr15() -> void;
extern fn isr16() -> void;
extern fn isr17() -> void;
extern fn isr18() -> void;
extern fn isr19() -> void;
extern fn isr20() -> void;
extern fn isr21() -> void;
extern fn isr22() -> void;
extern fn isr23() -> void;
extern fn isr24() -> void;
extern fn isr25() -> void;
extern fn isr26() -> void;
extern fn isr27() -> void;
extern fn isr28() -> void;
extern fn isr29() -> void;
extern fn isr30() -> void;
extern fn isr31() -> void;

// IRQ stubs (remapped to 32-47)
extern fn irq0()  -> void;  // Timer (PIT)
extern fn irq1()  -> void;  // Keyboard
extern fn irq2()  -> void;  // Cascade
extern fn irq3()  -> void;  // COM2
extern fn irq4()  -> void;  // COM1
extern fn irq5()  -> void;
extern fn irq6()  -> void;
extern fn irq7()  -> void;
extern fn irq8()  -> void;  // RTC
extern fn irq9()  -> void;
extern fn irq10() -> void;
extern fn irq11() -> void;
extern fn irq12() -> void;  // Mouse
extern fn irq13() -> void;
extern fn irq14() -> void;  // ATA primary
extern fn irq15() -> void;  // ATA secondary

// Syscall stub
extern fn isr128() -> void;

// =============================================================================
// Initialization
// =============================================================================
pub fn init() -> void {
    // Zero all entries
    for i in 0..IDT_ENTRIES {
        set_gate(i, 0, 0, 0, 0);
    }

    // CPU Exceptions (0-31)
    set_gate(0,  cast(u64, isr0  as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(1,  cast(u64, isr1  as *void), KERNEL_CS, GATE_TRAP, 0);
    set_gate(2,  cast(u64, isr2  as *void), KERNEL_CS, GATE_INTERRUPT, 2);  // NMI uses IST2
    set_gate(3,  cast(u64, isr3  as *void), KERNEL_CS, GATE_TRAP, 0);
    set_gate(4,  cast(u64, isr4  as *void), KERNEL_CS, GATE_TRAP, 0);
    set_gate(5,  cast(u64, isr5  as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(6,  cast(u64, isr6  as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(7,  cast(u64, isr7  as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(8,  cast(u64, isr8  as *void), KERNEL_CS, GATE_INTERRUPT, 1);  // Double fault uses IST1
    set_gate(9,  cast(u64, isr9  as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(10, cast(u64, isr10 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(11, cast(u64, isr11 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(12, cast(u64, isr12 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(13, cast(u64, isr13 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(14, cast(u64, isr14 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(15, cast(u64, isr15 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(16, cast(u64, isr16 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(17, cast(u64, isr17 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(18, cast(u64, isr18 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(19, cast(u64, isr19 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(20, cast(u64, isr20 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(21, cast(u64, isr21 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(22, cast(u64, isr22 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(23, cast(u64, isr23 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(24, cast(u64, isr24 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(25, cast(u64, isr25 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(26, cast(u64, isr26 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(27, cast(u64, isr27 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(28, cast(u64, isr28 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(29, cast(u64, isr29 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(30, cast(u64, isr30 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(31, cast(u64, isr31 as *void), KERNEL_CS, GATE_INTERRUPT, 0);

    // Hardware IRQs (remapped to 32-47)
    set_gate(32, cast(u64, irq0  as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(33, cast(u64, irq1  as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(34, cast(u64, irq2  as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(35, cast(u64, irq3  as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(36, cast(u64, irq4  as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(37, cast(u64, irq5  as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(38, cast(u64, irq6  as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(39, cast(u64, irq7  as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(40, cast(u64, irq8  as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(41, cast(u64, irq9  as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(42, cast(u64, irq10 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(43, cast(u64, irq11 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(44, cast(u64, irq12 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(45, cast(u64, irq13 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(46, cast(u64, irq14 as *void), KERNEL_CS, GATE_INTERRUPT, 0);
    set_gate(47, cast(u64, irq15 as *void), KERNEL_CS, GATE_INTERRUPT, 0);

    // System call (INT 0x80) — accessible from ring 3
    set_gate(128, cast(u64, isr128 as *void), KERNEL_CS, GATE_USER_INT, 0);

    // Load IDT
    idt_ptr.limit = cast(u16, sizeof(IDTEntry) * IDT_ENTRIES - 1);
    idt_ptr.base  = cast(u64, &idt[0] as *void);

    asm {
        "lidt [rdi]"
        :
        : "D"(&idt_ptr)
        : "memory"
    }

    serial.println("    IDT initialized (256 entries).");
}

// =============================================================================
// Interrupt Dispatcher (called from assembly stubs)
// =============================================================================
pub fn interrupt_handler(frame: *InterruptFrame) -> void {
    let int_no: u64 = frame.*.int_no;

    if int_no < 32 {
        // CPU Exception
        exception_handler(frame);
    } else if int_no < 48 {
        // Hardware IRQ
        let irq: u64 = int_no - 32;
        irq_handler(irq, frame);
        pic.send_eoi(cast(u8, irq));
    } else if int_no == 128 {
        // System call
        syscall_handler(frame);
    }
}

fn exception_handler(frame: *InterruptFrame) -> void {
    let int_no: u64 = frame.*.int_no;

    serial.print("EXCEPTION: ");
    if int_no < 32 {
        serial.println(EXCEPTION_NAMES[int_no]);
    }

    serial.print("  Error Code: ");
    serial.print_hex(frame.*.error_code);
    serial.println("");

    serial.print("  RIP: ");
    serial.print_hex(frame.*.rip);
    serial.println("");

    // Page fault: print CR2 (faulting address)
    if int_no == 14 {
        let cr2: u64;
        asm {
            "mov rax, cr2"
            : "=a"(cr2)
            :
            :
        }
        serial.print("  CR2 (fault addr): ");
        serial.print_hex(cr2);
        serial.println("");
    }

    // Double fault and other unrecoverable exceptions
    if int_no == 8 || int_no == 18 {
        main.panic("Unrecoverable CPU exception");
    }
}

fn irq_handler(irq: u64, frame: *InterruptFrame) -> void {
    switch irq {
        case 0: pit.handle_irq();           // Timer
        case 1: keyboard.handle_irq();      // Keyboard
        case 12: mouse.handle_irq();         // Mouse
        default: {
            // Unhandled IRQ
        }
    }
}

fn syscall_handler(frame: *InterruptFrame) -> void {
    // Dispatch to syscall table
    // RAX = syscall number, RDI/RSI/RDX/R10/R8/R9 = arguments
    // Return value goes in RAX
    import kernel.syscall.dispatch;
    frame.*.rax = dispatch.handle(
        frame.*.rax,
        frame.*.rdi,
        frame.*.rsi,
        frame.*.rdx,
        frame.*.r10,
        frame.*.r8,
        frame.*.r9
    );
}
