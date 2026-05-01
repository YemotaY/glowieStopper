// =============================================================================
// glowieStopper Text Editor (ted) — Simple Terminal Text Editor
// =============================================================================
// Minimal text editor for glowieStopper. Reads file into memory, allows editing,
// saves back. Controls: Ctrl+S save, Ctrl+Q quit, arrows to navigate.
// =============================================================================

module user.ted.main;

import lib.io.print;
import lib.io.file;
import lib.core.string;
import lib.core.mem;
import lib.sys.syscall;
import lib.sys.process;

const MAX_LINES:    usize = 1024;
const MAX_LINE_LEN: usize = 256;
const MAX_FILE:     usize = 262144;  // 256KB

struct EditorState {
    lines:      [[u8; 256]; 1024],
    line_count: usize,
    cursor_x:   usize,
    cursor_y:   usize,
    scroll_y:   usize,
    filename:   [u8; 256],
    modified:   bool,
    running:    bool,
    screen_rows: u32,
    screen_cols: u32,
}

let mut ed: EditorState;

pub fn main() -> i32 {
    ed.line_count = 1;
    ed.cursor_x = 0;
    ed.cursor_y = 0;
    ed.scroll_y = 0;
    ed.modified = false;
    ed.running = true;
    ed.screen_rows = 24;
    ed.screen_cols = 80;
    mem.zero(&mut ed.lines[0][0], MAX_LINE_LEN);
    mem.zero(&mut ed.filename[0], 256);

    let args: *process.ProgramArgs = process.get_args();
    if args.*.argc > 1 {
        let path: *u8 = process.get_arg(1);
        string.copy_n(&mut ed.filename[0], path, 255);
        load_file(path);
    }

    // Clear screen
    print.write_str("\x1b[2J\x1b[H");
    draw_screen();

    while ed.running {
        let mut buf: [u8; 8];
        let n: i64 = syscall.read(0, &mut buf[0], 1);
        if n <= 0 { continue; }

        handle_key(buf[0]);
        draw_screen();
    }

    print.write_str("\x1b[2J\x1b[H");
    return 0;
}

fn load_file(path: *u8) -> void {
    let f: file.File = file.open(path, file.O_RDONLY);
    if !file.is_valid(&f) { return; }

    let mut buf: [u8; 262144];
    let size: i64 = file.read_all(&f, &mut buf[0], MAX_FILE);
    file.close(&mut f);

    if size <= 0 { return; }

    // Split into lines
    ed.line_count = 0;
    let mut line_start: usize = 0;
    let mut i: usize = 0;
    while i < cast(usize, size) && ed.line_count < MAX_LINES {
        if buf[i] == '\n' {
            let len: usize = i - line_start;
            let copy_len: usize = if len > MAX_LINE_LEN - 1 { MAX_LINE_LEN - 1 } else { len };
            mem.copy(&mut ed.lines[ed.line_count][0], &buf[line_start], copy_len);
            ed.lines[ed.line_count][copy_len] = 0;
            ed.line_count = ed.line_count + 1;
            line_start = i + 1;
        }
        i = i + 1;
    }

    // Last line (no trailing newline)
    if line_start < cast(usize, size) && ed.line_count < MAX_LINES {
        let len: usize = cast(usize, size) - line_start;
        let copy_len: usize = if len > MAX_LINE_LEN - 1 { MAX_LINE_LEN - 1 } else { len };
        mem.copy(&mut ed.lines[ed.line_count][0], &buf[line_start], copy_len);
        ed.lines[ed.line_count][copy_len] = 0;
        ed.line_count = ed.line_count + 1;
    }

    if ed.line_count == 0 { ed.line_count = 1; }
}

fn save_file() -> void {
    if string.is_empty(&ed.filename[0]) {
        set_status("No filename");
        return;
    }

    let f: file.File = file.open(&ed.filename[0], file.O_WRONLY | file.O_CREATE | file.O_TRUNC);
    if !file.is_valid(&f) {
        set_status("Cannot save");
        return;
    }

    for i in 0..ed.line_count {
        let len: usize = string.len(&ed.lines[i][0]);
        file.write(&f, &ed.lines[i][0], len);
        file.write_str(&f, "\n");
    }

    file.close(&mut f);
    ed.modified = false;
    set_status("Saved");
}

fn handle_key(c: u8) -> void {
    // Ctrl+Q = quit
    if c == 17 { ed.running = false; return; }
    // Ctrl+S = save
    if c == 19 { save_file(); return; }

    // Escape sequence (arrow keys)
    if c == 27 {
        let mut seq: [u8; 4];
        syscall.read(0, &mut seq[0], 2);
        if seq[0] == '[' {
            switch seq[1] {
                case 'A': { move_up(); }    // Up
                case 'B': { move_down(); }  // Down
                case 'C': { move_right(); } // Right
                case 'D': { move_left(); }  // Left
            }
        }
        return;
    }

    // Backspace
    if c == 127 || c == 8 {
        if ed.cursor_x > 0 {
            delete_char();
        } else if ed.cursor_y > 0 {
            join_lines();
        }
        return;
    }

    // Enter
    if c == '\n' || c == '\r' {
        split_line();
        return;
    }

    // Regular character
    if c >= 0x20 && c < 0x7F {
        insert_char(c);
    }
}

fn insert_char(c: u8) -> void {
    let line: *mut u8 = &mut ed.lines[ed.cursor_y][0];
    let len: usize = string.len(line);
    if len >= MAX_LINE_LEN - 1 { return; }

    // Shift right
    let mut i: usize = len + 1;
    while i > ed.cursor_x {
        (line + i).* = (line + i - 1).*;
        i = i - 1;
    }
    (line + ed.cursor_x).* = c;
    ed.cursor_x = ed.cursor_x + 1;
    ed.modified = true;
}

fn delete_char() -> void {
    let line: *mut u8 = &mut ed.lines[ed.cursor_y][0];
    let len: usize = string.len(line);
    if ed.cursor_x == 0 { return; }

    let mut i: usize = ed.cursor_x - 1;
    while i < len {
        (line + i).* = (line + i + 1).*;
        i = i + 1;
    }
    ed.cursor_x = ed.cursor_x - 1;
    ed.modified = true;
}

fn split_line() -> void {
    if ed.line_count >= MAX_LINES { return; }

    // Shift lines down
    let mut i: usize = ed.line_count;
    while i > ed.cursor_y + 1 {
        mem.copy(&mut ed.lines[i][0], &ed.lines[i - 1][0], MAX_LINE_LEN);
        i = i - 1;
    }

    // Split current line at cursor
    let src: *u8 = &ed.lines[ed.cursor_y][0];
    let remainder: usize = string.len(src) - ed.cursor_x;
    mem.copy(&mut ed.lines[ed.cursor_y + 1][0], src + ed.cursor_x, remainder);
    ed.lines[ed.cursor_y + 1][remainder] = 0;
    ed.lines[ed.cursor_y][ed.cursor_x] = 0;

    ed.line_count = ed.line_count + 1;
    ed.cursor_y = ed.cursor_y + 1;
    ed.cursor_x = 0;
    ed.modified = true;
}

fn join_lines() -> void {
    // Join current line with previous
    let prev_len: usize = string.len(&ed.lines[ed.cursor_y - 1][0]);
    let cur_len: usize = string.len(&ed.lines[ed.cursor_y][0]);

    if prev_len + cur_len >= MAX_LINE_LEN { return; }

    mem.copy(&mut ed.lines[ed.cursor_y - 1][prev_len],
             &ed.lines[ed.cursor_y][0], cur_len + 1);

    // Shift lines up
    let mut i: usize = ed.cursor_y;
    while i + 1 < ed.line_count {
        mem.copy(&mut ed.lines[i][0], &ed.lines[i + 1][0], MAX_LINE_LEN);
        i = i + 1;
    }
    ed.line_count = ed.line_count - 1;
    ed.cursor_y = ed.cursor_y - 1;
    ed.cursor_x = prev_len;
    ed.modified = true;
}

fn move_up()    -> void { if ed.cursor_y > 0 { ed.cursor_y = ed.cursor_y - 1; clamp_x(); } }
fn move_down()  -> void { if ed.cursor_y + 1 < ed.line_count { ed.cursor_y = ed.cursor_y + 1; clamp_x(); } }
fn move_left()  -> void { if ed.cursor_x > 0 { ed.cursor_x = ed.cursor_x - 1; } }
fn move_right() -> void {
    let len: usize = string.len(&ed.lines[ed.cursor_y][0]);
    if ed.cursor_x < len { ed.cursor_x = ed.cursor_x + 1; }
}

fn clamp_x() -> void {
    let len: usize = string.len(&ed.lines[ed.cursor_y][0]);
    if ed.cursor_x > len { ed.cursor_x = len; }
}

// =============================================================================
// Screen Drawing
// =============================================================================
fn draw_screen() -> void {
    print.write_str("\x1b[H");  // Home

    // Adjust scroll
    if ed.cursor_y < ed.scroll_y { ed.scroll_y = ed.cursor_y; }
    if ed.cursor_y >= ed.scroll_y + cast(usize, ed.screen_rows) - 2 {
        ed.scroll_y = ed.cursor_y - cast(usize, ed.screen_rows) + 3;
    }

    let mut row: u32 = 0;
    while row < ed.screen_rows - 2 {
        let line_idx: usize = ed.scroll_y + cast(usize, row);
        print.write_str("\x1b[K");  // Clear line
        if line_idx < ed.line_count {
            print.write_str(&ed.lines[line_idx][0]);
        } else {
            print.write_char('~');
        }
        print.write_str("\r\n");
        row = row + 1;
    }

    // Status bar
    print.write_str("\x1b[7m");  // Reverse video
    let mod_char: *u8 = if ed.modified { "[+] " } else { "    " };
    print.write_str(mod_char);
    print.write_str(&ed.filename[0]);
    print.write_str(" | L");
    print.print_u64(cast(u64, ed.cursor_y + 1));
    print.write_str(" C");
    print.print_u64(cast(u64, ed.cursor_x + 1));
    print.write_str("\x1b[K\x1b[0m\r\n");

    // Help line
    print.write_str("Ctrl+S: Save | Ctrl+Q: Quit\x1b[K");

    // Position cursor
    let screen_y: u32 = cast(u32, ed.cursor_y - ed.scroll_y) + 1;
    let screen_x: u32 = cast(u32, ed.cursor_x) + 1;
    print.write_str("\x1b[");
    print.print_u64(cast(u64, screen_y));
    print.write_char(';');
    print.print_u64(cast(u64, screen_x));
    print.write_char('H');
}

fn set_status(msg: *u8) -> void {
    // Flash status in status bar
    print.write_str("\x1b[");
    print.print_u64(cast(u64, ed.screen_rows - 1));
    print.write_str(";1H\x1b[7m ");
    print.write_str(msg);
    print.write_str(" \x1b[K\x1b[0m");
}
