// =============================================================================
// glowieStopper HAL — x86_64 Port I/O
// =============================================================================

module kernel.hal.x86_64.io;

pub fn out_u8(port: u16, value: u8) -> void {
    asm volatile {
        "out dx, al"
        :
        : "d"(port), "a"(value)
        :
    }
}

pub fn out_u16(port: u16, value: u16) -> void {
    asm volatile {
        "out dx, ax"
        :
        : "d"(port), "a"(value)
        :
    }
}

pub fn out_u32(port: u16, value: u32) -> void {
    asm volatile {
        "out dx, eax"
        :
        : "d"(port), "a"(value)
        :
    }
}

pub fn in_u8(port: u16) -> u8 {
    let val: u8;
    asm volatile {
        "in al, dx"
        : "=a"(val)
        : "d"(port)
        :
    }
    return val;
}

pub fn in_u16(port: u16) -> u16 {
    let val: u16;
    asm volatile {
        "in ax, dx"
        : "=a"(val)
        : "d"(port)
        :
    }
    return val;
}

pub fn in_u32(port: u16) -> u32 {
    let val: u32;
    asm volatile {
        "in eax, dx"
        : "=a"(val)
        : "d"(port)
        :
    }
    return val;
}

// Short delay by writing to unused port 0x80
pub fn io_wait() -> void {
    asm volatile {
        "out 0x80, al"
        :
        : "a"(cast(u8, 0))
        :
    }
}

// Block input — read `count` u16 values from port into buffer
pub fn insw(port: u16, buffer: *mut u16, count: usize) -> void {
    asm volatile {
        "rep insw"
        : "=D"(buffer), "=c"(count)
        : "d"(port), "0"(buffer), "1"(count)
        : "memory"
    }
}

// Block output — write `count` u16 values from buffer to port
pub fn outsw(port: u16, buffer: *u16, count: usize) -> void {
    asm volatile {
        "rep outsw"
        : "=S"(buffer), "=c"(count)
        : "d"(port), "0"(buffer), "1"(count)
        :
    }
}
