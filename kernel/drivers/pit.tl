// =============================================================================
// glowieStopper Kernel — PIT (Programmable Interval Timer) Driver
// =============================================================================
// Channel 0 of the 8254 PIT, used as the system timer for preemptive scheduling.
// Generates IRQ0 at a configurable frequency (default: 1000 Hz = 1ms tick).
// =============================================================================

module kernel.drivers.pit;

import kernel.drivers.pic;
import kernel.proc.scheduler;

// =============================================================================
// PIT Ports
// =============================================================================
const PIT_CHANNEL0: u16 = 0x40;
const PIT_CHANNEL1: u16 = 0x41;
const PIT_CHANNEL2: u16 = 0x42;
const PIT_COMMAND:  u16 = 0x43;

const PIT_BASE_FREQ: u32 = 1193182;  // Base frequency in Hz

// =============================================================================
// I/O
// =============================================================================
fn outb(port: u16, value: u8) -> void {
    asm { "out dx, al" : : "d"(port), "a"(value) : }
}

// =============================================================================
// State
// =============================================================================
let mut tick_count: u64 = 0;
let mut frequency: u32 = 0;

// =============================================================================
// Initialization
// =============================================================================
pub fn init(hz: u32) -> void {
    frequency = hz;

    // Calculate divisor
    let divisor: u32 = PIT_BASE_FREQ / hz;

    // Channel 0, access mode: lobyte/hibyte, mode 3 (square wave)
    outb(PIT_COMMAND, 0x36);

    // Send divisor
    outb(PIT_CHANNEL0, cast(u8, divisor & 0xFF));          // Low byte
    outb(PIT_CHANNEL0, cast(u8, (divisor >> 8) & 0xFF));   // High byte

    // Unmask IRQ0
    pic.unmask(0);
}

// =============================================================================
// IRQ Handler (called from IDT dispatch)
// =============================================================================
pub fn handle_irq() -> void {
    tick_count = tick_count + 1;

    // Notify scheduler every tick
    scheduler.tick();
}

// =============================================================================
// Time Functions
// =============================================================================

pub fn get_ticks() -> u64 {
    return tick_count;
}

pub fn get_uptime_ms() -> u64 {
    if frequency == 0 {
        return 0;
    }
    return (tick_count * 1000) / cast(u64, frequency);
}

pub fn sleep_ms(ms: u32) -> void {
    let target: u64 = tick_count + (cast(u64, ms) * cast(u64, frequency)) / 1000;
    while tick_count < target {
        asm { "hlt" : : : }
    }
}
