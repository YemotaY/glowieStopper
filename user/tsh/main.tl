// =============================================================================
// glowieStopper Shell (tsh) — Interactive Command Shell
// =============================================================================
// The default glowieStopper user shell. Reads commands, executes builtins or
// spawns programs from /bin.
// =============================================================================

module user.tsh.main;

import lib.io.print;
import lib.io.file;
import lib.core.string;
import lib.core.mem;
import lib.sys.syscall;
import lib.sys.process;

const MAX_INPUT: usize = 512;
const MAX_ARGS:  usize = 32;
const MAX_HISTORY: usize = 64;

let mut history: [[u8; 512]; 64];
let mut history_count: usize = 0;
let mut running: bool = true;

pub fn main() -> i32 {
    print.println("glowieStopper Shell v0.1.0");
    print.println("Type 'help' for available commands.\n");

    while running {
        print_prompt();

        let mut line: [u8; 512];
        let len: i64 = read_line(&mut line[0], MAX_INPUT);
        if len <= 0 { continue; }

        // Trim newline
        let slen: usize = string.len(&line[0]);
        if slen > 0 && line[slen - 1] == '\n' {
            line[slen - 1] = 0;
        }
        if string.is_empty(&line[0]) { continue; }

        // Add to history
        if history_count < MAX_HISTORY {
            string.copy_n(&mut history[history_count][0], &line[0], 511);
            history_count = history_count + 1;
        }

        execute_line(&line[0]);
    }

    return 0;
}

fn print_prompt() -> void {
    print.write_str("\x1b[32mt\x1b[0m:\x1b[34m/\x1b[0m$ ");
}

fn read_line(buf: *mut u8, max: usize) -> i64 {
    return syscall.read(0, buf, max);
}

// =============================================================================
// Command Execution
// =============================================================================
fn execute_line(line: *u8) -> void {
    // Parse into argv
    let mut argv: [*u8; 32];
    let mut argc: usize = 0;
    let mut buf: [u8; 512];
    string.copy_n(&mut buf[0], line, 511);

    let mut tok: *u8 = &mut buf[0];
    let mut i: usize = 0;
    let len: usize = string.len(&buf[0]);

    // Simple tokenizer: split on spaces
    let mut in_token: bool = false;
    while i <= len {
        if i == len || buf[i] == ' ' || buf[i] == '\t' {
            if in_token && argc < MAX_ARGS {
                buf[i] = 0;
                argv[argc] = tok;
                argc = argc + 1;
                in_token = false;
            }
        } else if !in_token {
            tok = &mut buf[i];
            in_token = true;
        }
        i = i + 1;
    }

    if argc == 0 { return; }

    // Check builtins
    if string.equal(argv[0], "help")    { cmd_help(); }
    else if string.equal(argv[0], "exit")    { running = false; }
    else if string.equal(argv[0], "echo")    { cmd_echo(argv, argc); }
    else if string.equal(argv[0], "ls")      { cmd_ls(argv, argc); }
    else if string.equal(argv[0], "cat")     { cmd_cat(argv, argc); }
    else if string.equal(argv[0], "cd")      { cmd_cd(argv, argc); }
    else if string.equal(argv[0], "pwd")     { cmd_pwd(); }
    else if string.equal(argv[0], "clear")   { cmd_clear(); }
    else if string.equal(argv[0], "history") { cmd_history(); }
    else if string.equal(argv[0], "mkdir")   { cmd_mkdir(argv, argc); }
    else {
        // Try to run external program
        run_external(argv[0]);
    }
}

// =============================================================================
// Built-in Commands
// =============================================================================
fn cmd_help() -> void {
    print.println("glowieStopper Shell Built-in Commands:");
    print.println("  help      - Show this help");
    print.println("  exit      - Exit shell");
    print.println("  echo      - Print text");
    print.println("  ls [dir]  - List directory");
    print.println("  cat file  - Show file contents");
    print.println("  cd dir    - Change directory");
    print.println("  pwd       - Print working directory");
    print.println("  clear     - Clear screen");
    print.println("  history   - Command history");
    print.println("  mkdir dir - Create directory");
}

fn cmd_echo(argv: *[*u8; 32], argc: usize) -> void {
    let mut i: usize = 1;
    while i < argc {
        if i > 1 { print.write_char(' '); }
        print.write_str(argv.*[i]);
        i = i + 1;
    }
    print.write_char('\n');
}

fn cmd_ls(argv: *[*u8; 32], argc: usize) -> void {
    let path: *u8 = if argc > 1 { argv.*[1] } else { "/" };
    let fd: i64 = syscall.open(path, 0);  // O_RDONLY
    if fd < 0 {
        print.eprint("ls: cannot access '");
        print.eprint(path);
        print.eprintln("'");
        return;
    }

    let mut buf: [u8; 4096];
    let n: i64 = syscall.read(cast(u32, fd), &mut buf[0], 4096);
    if n > 0 {
        print.write_str(&buf[0]);
    }
    syscall.close(cast(u32, fd));
}

fn cmd_cat(argv: *[*u8; 32], argc: usize) -> void {
    if argc < 2 {
        print.eprintln("cat: missing file operand");
        return;
    }

    let fd: i64 = syscall.open(argv.*[1], 0);
    if fd < 0 {
        print.eprint("cat: ");
        print.eprint(argv.*[1]);
        print.eprintln(": No such file");
        return;
    }

    let mut buf: [u8; 4096];
    let mut total: i64 = 0;
    loop {
        let n: i64 = syscall.read(cast(u32, fd), &mut buf[0], 4096);
        if n <= 0 { break; }
        syscall.write(1, &buf[0], cast(usize, n));
        total = total + n;
    }

    syscall.close(cast(u32, fd));
}

fn cmd_cd(argv: *[*u8; 32], argc: usize) -> void {
    if argc < 2 {
        print.eprintln("cd: missing directory");
        return;
    }
    // In glowieStopper, cd is handled by changing the process CWD
    // For now, just acknowledge
    print.print("cd: ");
    print.println(argv.*[1]);
}

fn cmd_pwd() -> void {
    print.println("/");
}

fn cmd_clear() -> void {
    // ANSI clear screen
    print.write_str("\x1b[2J\x1b[H");
}

fn cmd_history() -> void {
    for i in 0..history_count {
        print.print_u64(cast(u64, i + 1));
        print.write_str("  ");
        print.println(&history[i][0]);
    }
}

fn cmd_mkdir(argv: *[*u8; 32], argc: usize) -> void {
    if argc < 2 {
        print.eprintln("mkdir: missing directory name");
        return;
    }
    let result: i64 = syscall.mkdir(argv.*[1]);
    if result < 0 {
        print.eprint("mkdir: cannot create '");
        print.eprint(argv.*[1]);
        print.eprintln("'");
    }
}

fn run_external(name: *u8) -> void {
    // Try /bin/<name>
    let mut path: [u8; 256];
    string.copy(&mut path[0], "/bin/");
    string.append(&mut path[0], 256, name);

    let pid: i64 = syscall.exec(&path[0]);
    if pid < 0 {
        print.eprint("tsh: command not found: ");
        print.eprintln(name);
        return;
    }

    // Wait for child
    syscall.wait(cast(u32, pid));
}
