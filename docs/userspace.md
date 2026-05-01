# Writing Userspace Programs

## Basics

Every glowieStopper userspace program is a `.tl` file with a `pub fn main() -> i32`.

```tl
module myprogram;

import lib.io.print;

pub fn main() -> i32 {
    print.println("Hello from userspace!");
    return 0;
}
```

## Building

```
tlc myprogram.tl -o myprogram.tobj      # Compile
tlink myprogram.tobj lib/*.tobj -o myprogram  # Link with stdlib
```

## Available Libraries

### I/O (`lib.io`)
- `print.print(s)` — Print string
- `print.println(s)` — Print string + newline
- `print.print_u64(n)` — Print unsigned integer
- `print.print_i64(n)` — Print signed integer
- `print.print_hex(n)` — Print hex
- `file.open(path, flags)` — Open a file
- `file.read(f, buf, len)` — Read from file
- `file.write(f, buf, len)` — Write to file
- `file.close(f)` — Close file

### Core (`lib.core`)
- `string.len(s)` — String length
- `string.copy(dst, src)` — Copy string
- `string.equal(a, b)` — Compare strings
- `string.contains(s, sub)` — Substring check
- `mem.copy(dst, src, n)` — Copy memory
- `mem.set(dst, val, n)` — Fill memory
- `mem.zero(dst, n)` — Zero memory
- `math.min_u64(a, b)`, `max_u64(a, b)` — Min/max

### Collections (`lib.collections`)
- `list.List` — Growable array
- `map.HashMap` — Hash map
- `ring.RingBuffer` — FIFO ring buffer

### System (`lib.sys`)
- `syscall.exit(code)` — Exit process
- `syscall.fork()` — Fork
- `syscall.exec(path, argv)` — Execute
- `syscall.open(path, flags)` — Open file
- `syscall.read(fd, buf, len)` — Read
- `syscall.write(fd, buf, len)` — Write
- `process.get_pid()` — Get PID
- `process.get_args()` — Get command-line args

## File Flags

| Flag        | Value | Description       |
|-------------|-------|-------------------|
| `O_RDONLY`  | 0     | Read only         |
| `O_WRONLY`  | 1     | Write only        |
| `O_RDWR`   | 2     | Read + write      |
| `O_CREATE`  | 64    | Create if missing |
| `O_TRUNC`   | 512   | Truncate          |
| `O_APPEND`  | 1024  | Append mode       |

## Example: File Copy

```tl
module mycopy;

import lib.io.file;
import lib.io.print;
import lib.sys.process;

pub fn main() -> i32 {
    let args: *process.ProgramArgs = process.get_args();
    if args.*.argc < 3 {
        print.println("Usage: mycopy <src> <dst>");
        return 1;
    }

    let src: file.File = file.open(process.get_arg(1), file.O_RDONLY);
    let dst: file.File = file.open(process.get_arg(2),
                                    file.O_WRONLY | file.O_CREATE | file.O_TRUNC);

    let mut buf: [u8; 4096];
    let mut n: i64 = file.read(&src, &mut buf[0], 4096);
    while n > 0 {
        file.write(&dst, &buf[0], cast(usize, n));
        n = file.read(&src, &mut buf[0], 4096);
    }

    file.close(&mut src);
    file.close(&mut dst);
    return 0;
}
```
