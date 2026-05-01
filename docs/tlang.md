# tLang Quick Reference

## Types

| Type    | Size   | Description           |
|---------|--------|-----------------------|
| `bool`  | 1 byte | `true` / `false`      |
| `u8`    | 1 byte | Unsigned 8-bit        |
| `u16`   | 2 bytes| Unsigned 16-bit       |
| `u32`   | 4 bytes| Unsigned 32-bit       |
| `u64`   | 8 bytes| Unsigned 64-bit       |
| `i8`    | 1 byte | Signed 8-bit          |
| `i16`   | 2 bytes| Signed 16-bit         |
| `i32`   | 4 bytes| Signed 32-bit         |
| `i64`   | 8 bytes| Signed 64-bit         |
| `usize` | 8 bytes| Pointer-sized unsigned|
| `isize` | 8 bytes| Pointer-sized signed  |
| `void`  | 0 bytes| No value              |

## Pointers & Arrays

```tl
let p: *u8 = &buffer[0];       // Immutable pointer
let mp: *mut u8 = &mut buf[0]; // Mutable pointer
let arr: [u8; 256];            // Fixed-size array
```

## Functions

```tl
fn add(a: i32, b: i32) -> i32 {
    return a + b;
}

pub fn main() -> i32 {
    let result: i32 = add(2, 3);
    return 0;
}
```

## Structs & Methods

```tl
struct Point {
    x: i32,
    y: i32,
}

impl Point {
    fn distance(self: *Point, other: *Point) -> i32 {
        let dx: i32 = self.*.x - other.*.x;
        let dy: i32 = self.*.y - other.*.y;
        return math.isqrt(cast(u64, dx * dx + dy * dy));
    }
}
```

## Control Flow

```tl
// If/else
if x > 0 {
    // ...
} else if x < 0 {
    // ...
} else {
    // ...
}

// While loop
while condition {
    // ...
}

// For range
for i in 0..10 {
    // i goes 0, 1, 2, ..., 9
}

// Switch
switch value {
    case 1: { /* ... */ }
    case 2: { /* ... */ }
    default: { /* ... */ }
}
```

## Variables

```tl
let x: i32 = 42;           // Immutable
let mut y: i32 = 0;        // Mutable
const MAX: usize = 1024;   // Compile-time constant
```

## Modules & Imports

```tl
module my_module;

import lib.io.print;
import lib.core.string;

pub fn exported() -> void { /* visible outside module */ }
fn internal() -> void { /* module-private */ }
```

## Inline Assembly

```tl
asm {
    "mov rax, 60"    // syscall number
    "xor rdi, rdi"   // exit code 0
    "syscall"
}
```

## Defer

```tl
fn process_file(path: *u8) -> i32 {
    let f: file.File = file.open(path, file.O_RDONLY);
    defer file.close(&mut f);  // Runs when function exits
    // ... work with file ...
    return 0;
}
```

## Casting

```tl
let wide: u64 = cast(u64, narrow_u8);
let ptr: *u8 = cast(*u8, address);
```

## Special Attributes

- `pub` — Export symbol from module
- `@unchecked` — Disable bounds checking
- `@packed` — Packed struct layout
- `@align(N)` — Custom alignment
