# tLang — Language Specification v0.1

## Overview

tLang is a systems programming language designed for glowieStopper. It occupies a
similar niche to C but with modern ergonomics: explicit memory management, stronger
types, better syntax, and first-class support for OS development.

**Design Philosophy:**
- Explicit over implicit (no hidden allocations, no GC)
- Zero-cost abstractions where possible
- Minimal runtime (suitable for kernel code)
- Readable, consistent syntax
- Compile-time safety without runtime overhead

---

## 1. Lexical Structure

### Keywords
```
fn struct enum union type let mut const if else while for
break continue return switch case default import module
pub extern volatile inline asm sizeof alignof typeof
null true false as cast defer
```

### Basic Types
```
u8  u16  u32  u64  usize     -- Unsigned integers
i8  i16  i32  i64  isize     -- Signed integers
f32 f64                       -- Floating point
bool                          -- Boolean (true/false)
char                          -- Unicode scalar value (u32)
void                          -- No value
```

### Pointer Types
```
*T          -- Raw pointer to T (nullable)
*mut T      -- Mutable raw pointer to T
&T          -- Reference (non-null pointer)
&mut T      -- Mutable reference
[T; N]      -- Fixed-size array of N elements
[*]T        -- Slice (pointer + length)
```

### Comments
```
// Line comment
/* Block comment (nestable) */
/// Documentation comment
```

---

## 2. Syntax

### Variable Declarations
```
let x: u32 = 42;              // Immutable binding
let mut y: u32 = 0;           // Mutable binding
const MAX_SIZE: usize = 4096; // Compile-time constant
```

### Functions
```
fn add(a: i32, b: i32) -> i32 {
    return a + b;
}

// Short form
fn square(x: i32) -> i32 = x * x;

// No return value
fn print_hello() -> void {
    io.print("Hello, glowieStopper!\n");
}

// Variadic (for printf-style)
fn printf(fmt: *u8, ...) -> void;

// Extern (for assembly linkage)
extern fn _outb(port: u16, value: u8) -> void;
```

### Structs
```
struct Point {
    x: i32,
    y: i32,
}

// Methods
impl Point {
    fn new(x: i32, y: i32) -> Point {
        return Point { x: x, y: y };
    }

    fn distance(self: &Point, other: &Point) -> f64 {
        let dx: f64 = cast(f64, self.x - other.x);
        let dy: f64 = cast(f64, self.y - other.y);
        return math.sqrt(dx * dx + dy * dy);
    }
}
```

### Enums
```
enum Color {
    Red = 0,
    Green = 1,
    Blue = 2,
}

// Tagged unions (sum types)
enum Result(T, E) {
    Ok(T),
    Err(E),
}
```

### Unions
```
union Register {
    full: u64,
    half: u32,
    quarter: u16,
    byte: u8,
}
```

### Control Flow
```
// If-else
if x > 0 {
    // ...
} else if x < 0 {
    // ...
} else {
    // ...
}

// While
while running {
    process_events();
}

// For (range-based)
for i in 0..100 {
    // i goes from 0 to 99
}

// For (over slice)
for item in items {
    process(item);
}

// Switch (exhaustive matching)
switch color {
    case Color.Red:   handle_red();
    case Color.Green: handle_green();
    case Color.Blue:  handle_blue();
}

// Defer (runs at scope exit)
fn read_file(path: *u8) -> i32 {
    let fd: i32 = sys.open(path, 0);
    defer sys.close(fd);

    // ... fd is automatically closed when function returns
    return 0;
}
```

### Inline Assembly
```
fn outb(port: u16, value: u8) -> void {
    asm {
        "out dx, al"
        : // no outputs
        : "d"(port), "a"(value)  // inputs
        : // no clobbers
    }
}

fn inb(port: u16) -> u8 {
    let result: u8;
    asm {
        "in al, dx"
        : "=a"(result)
        : "d"(port)
        :
    }
    return result;
}
```

### Modules and Imports
```
module kernel.mem;

import kernel.cpu.idt;
import lib.core.string;

// Public function (visible outside module)
pub fn init_pmm(memory_map: *MemoryEntry, count: usize) -> void {
    // ...
}

// Private function (module-internal)
fn mark_page_used(page: usize) -> void {
    // ...
}
```

---

## 3. Memory Model

### Philosophy
tLang uses **explicit manual memory management**. There is no garbage
collector and no automatic reference counting. The programmer controls every
allocation and deallocation.

### Stack Allocation
```
fn example() -> void {
    let buffer: [u8; 256];     // 256 bytes on stack
    let point: Point;          // Struct on stack
    // Automatically freed when function returns
}
```

### Heap Allocation
```
fn example() -> void {
    let p: *mut Point = mem.alloc(sizeof(Point)) as *mut Point;
    if p == null {
        return;
    }
    defer mem.free(p as *mut void);

    p.*.x = 10;
    p.*.y = 20;
}
```

### Pointer Dereferencing
```
let ptr: *u32 = get_pointer();
let value: u32 = ptr.*;          // Dereference
ptr.* = 42;                      // Write through pointer

let sp: *Point = get_point();
let x: i32 = sp.*.x;            // Access field through pointer
```

### Pointer Arithmetic
```
let base: *u8 = get_buffer();
let offset: *u8 = base + 10;   // Pointer arithmetic (byte-level)
let elem: *u32 = cast(*u32, base) + 3; // Advances by 3*sizeof(u32)
```

---

## 4. Type System

### Type Safety
- Strong typing: no implicit conversions between different types
- Explicit casts required: `cast(TargetType, value)`
- Pointer casts: `value as *TargetType`
- Size assertions at compile time: `static_assert(sizeof(PageEntry) == 8)`

### Type Aliases
```
type PhysAddr = u64;
type VirtAddr = u64;
type Pid = u32;
```

### Generics (Templates)
```
struct List(T) {
    data: *mut T,
    len: usize,
    cap: usize,
}

impl List(T) {
    fn push(self: &mut List(T), item: T) -> void {
        if self.len >= self.cap {
            self.grow();
        }
        (self.data + self.len).* = item;
        self.len = self.len + 1;
    }
}
```

### Compile-Time Evaluation
```
const PAGE_SIZE: usize = 4096;
const PAGE_MASK: usize = ~(PAGE_SIZE - 1);
const NUM_PAGES: usize = 0x100000000 / PAGE_SIZE;

// Compile-time function
comptime fn align_up(value: usize, align: usize) -> usize {
    return (value + align - 1) & ~(align - 1);
}
```

---

## 5. Safety Philosophy

tLang is **unsafe by default** (like C) but provides opt-in safety features:

1. **Bounds checking** for array access (can be disabled per-scope with `@unchecked`)
2. **Null pointer checks** for reference types (`&T` is never null)
3. **Integer overflow detection** in debug builds
4. **Defer** for cleanup (prevents resource leaks)
5. **No implicit type coercion** (prevents type confusion bugs)

```
// Unchecked block for performance-critical code
@unchecked {
    let val: u8 = buffer[index]; // No bounds check
}

// Normal code has bounds checks
let val: u8 = buffer[index]; // Runtime panic if out of bounds
```

---

## 6. Compilation Model

### Stages
```
Source (.tl) → Lexer → Tokens → Parser → AST → Sema → Typed AST → CodeGen → Assembly → Binary
```

1. **Lexer**: Converts source text to tokens
2. **Parser**: Builds AST from token stream (recursive descent)
3. **Semantic Analysis**: Type checking, name resolution, constant folding
4. **Code Generation**: Emits x86_64 assembly (or machine code directly)
5. **Assembly**: `tasm` converts assembly to object code
6. **Linking**: `tlink` produces final executable

### Calling Convention
- System V AMD64 ABI compatible
- First 6 integer/pointer args: RDI, RSI, RDX, RCX, R8, R9
- Return value in RAX
- Caller-saved: RAX, RCX, RDX, RSI, RDI, R8-R11
- Callee-saved: RBX, RBP, R12-R15
- Stack 16-byte aligned before CALL

### Object File Format (tObj)
```
struct tObjHeader {
    magic: [u8; 4],        // "TOBJ"
    version: u16,
    flags: u16,
    text_offset: u32,      // Code section
    text_size: u32,
    data_offset: u32,      // Data section
    data_size: u32,
    rodata_offset: u32,    // Read-only data
    rodata_size: u32,
    bss_size: u32,         // Uninitialized data
    sym_offset: u32,       // Symbol table
    sym_count: u32,
    rel_offset: u32,       // Relocation table
    rel_count: u32,
    str_offset: u32,       // String table
    str_size: u32,
}
```

### Executable Format (tExe)
```
struct tExeHeader {
    magic: [u8; 4],        // "TEXE"
    version: u16,
    arch: u16,             // 1=x86_64, 2=ARM64, 3=RISC-V
    entry_point: u64,      // Virtual address of entry
    text_offset: u64,
    text_size: u64,
    data_offset: u64,
    data_size: u64,
    bss_size: u64,
    load_addr: u64,        // Preferred load address
}
```

---

## 7. Example Programs

### Hello World
```
module examples.hello;

import lib.io;

fn main() -> i32 {
    io.println("Hello, glowieStopper!");
    return 0;
}
```

### Fibonacci
```
module examples.fibonacci;

import lib.io;

fn fibonacci(n: u64) -> u64 {
    if n <= 1 {
        return n;
    }
    return fibonacci(n - 1) + fibonacci(n - 2);
}

fn main() -> i32 {
    for i in 0..20 {
        let result: u64 = fibonacci(i);
        io.printf("fib(%llu) = %llu\n", i, result);
    }
    return 0;
}
```

### Kernel-Style Code
```
module kernel.mem.pmm;

import kernel.hal.x86_64.paging;
import lib.core.mem;

const PAGE_SIZE: usize = 4096;
const BITMAP_SIZE: usize = 1048576;  // 4GB / 4KB / 8 bits

let mut bitmap: [u8; BITMAP_SIZE];
let mut total_pages: usize = 0;
let mut free_pages: usize = 0;

pub fn init(memory_map: *MemoryEntry, count: usize) -> void {
    // Mark all pages as used initially
    mem.set(&mut bitmap[0], 0xFF, BITMAP_SIZE);

    // Free pages in available regions
    for i in 0..count {
        let entry: *MemoryEntry = memory_map + i;
        if entry.*.type == MEMORY_AVAILABLE {
            let base: usize = align_up(entry.*.base, PAGE_SIZE);
            let end: usize = align_down(entry.*.base + entry.*.length, PAGE_SIZE);

            let mut addr: usize = base;
            while addr < end {
                free_page(addr / PAGE_SIZE);
                addr = addr + PAGE_SIZE;
            }
        }
    }
}

pub fn alloc_page() -> usize {
    for i in 0..BITMAP_SIZE {
        if bitmap[i] != 0xFF {
            for bit in 0..8 {
                if (bitmap[i] & (1 << bit)) == 0 {
                    bitmap[i] = bitmap[i] | (1 << bit);
                    free_pages = free_pages - 1;
                    return (i * 8 + bit) * PAGE_SIZE;
                }
            }
        }
    }
    return 0;  // Out of memory
}

pub fn free_page(page_index: usize) -> void {
    let byte: usize = page_index / 8;
    let bit: u8 = cast(u8, page_index % 8);
    bitmap[byte] = bitmap[byte] & ~(1 << bit);
    free_pages = free_pages + 1;
}

fn align_up(value: usize, align: usize) -> usize {
    return (value + align - 1) & ~(align - 1);
}

fn align_down(value: usize, align: usize) -> usize {
    return value & ~(align - 1);
}
```

---

## 8. Grammar (EBNF Summary)

```ebnf
program        = { declaration } ;
declaration    = module_decl | import_decl | function_decl | struct_decl
               | enum_decl | union_decl | type_decl | const_decl | var_decl ;

module_decl    = "module" qualified_name ";" ;
import_decl    = "import" qualified_name ";" ;

function_decl  = [ "pub" | "extern" ] "fn" IDENT "(" params ")" "->" type block ;
params         = [ param { "," param } ] ;
param          = IDENT ":" type ;

struct_decl    = "struct" IDENT [ "(" type_params ")" ] "{" { field "," } "}" ;
field          = IDENT ":" type ;

type           = base_type | pointer_type | array_type | qualified_name ;
base_type      = "u8" | "u16" | "u32" | "u64" | "usize"
               | "i8" | "i16" | "i32" | "i64" | "isize"
               | "f32" | "f64" | "bool" | "char" | "void" ;
pointer_type   = "*" [ "mut" ] type ;
array_type     = "[" type ";" expr "]" ;

block          = "{" { statement } "}" ;
statement      = var_decl | assignment | if_stmt | while_stmt | for_stmt
               | return_stmt | defer_stmt | expr_stmt | block ;

var_decl       = "let" [ "mut" ] IDENT ":" type [ "=" expr ] ";" ;
assignment     = lvalue "=" expr ";" ;
if_stmt        = "if" expr block [ "else" ( if_stmt | block ) ] ;
while_stmt     = "while" expr block ;
for_stmt       = "for" IDENT "in" expr block ;
return_stmt    = "return" [ expr ] ";" ;
defer_stmt     = "defer" ( statement | block ) ;

expr           = unary { binop unary } ;
unary          = [ unop ] postfix ;
postfix        = primary { "." IDENT | "[" expr "]" | "(" args ")" | ".*" } ;
primary        = INT_LIT | STR_LIT | CHAR_LIT | IDENT | "(" expr ")"
               | "cast" "(" type "," expr ")" | "sizeof" "(" type ")" ;

binop          = "+" | "-" | "*" | "/" | "%" | "==" | "!=" | "<" | ">"
               | "<=" | ">=" | "&&" | "||" | "&" | "|" | "^" | "<<" | ">>" ;
unop           = "-" | "!" | "~" | "&" | "&mut" | "*" ;
```
