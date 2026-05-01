// =============================================================================
// glowieStopper Assembler (tasm) — Lexer
// =============================================================================
// Tokenizes x86_64 assembly source into a flat token list.
// =============================================================================

module toolchain.tasm.lexer;

import lib.core.string;
import lib.core.mem;

// =============================================================================
// Token Types
// =============================================================================
pub const TOK_INSTRUCTION: u8 = 1;   // mov, add, jmp, etc.
pub const TOK_REGISTER:    u8 = 2;   // rax, rbx, etc.
pub const TOK_NUMBER:      u8 = 3;   // 0x1234, 42
pub const TOK_LABEL:       u8 = 4;   // my_label:
pub const TOK_SYMBOL:      u8 = 5;   // reference to a label
pub const TOK_DIRECTIVE:   u8 = 6;   // section, global, db, dw, etc.
pub const TOK_STRING:      u8 = 7;   // "hello"
pub const TOK_COMMA:       u8 = 8;   // ,
pub const TOK_LBRACKET:    u8 = 9;   // [
pub const TOK_RBRACKET:    u8 = 10;  // ]
pub const TOK_PLUS:        u8 = 11;  // +
pub const TOK_MINUS:       u8 = 12;  // -
pub const TOK_STAR:        u8 = 13;  // *
pub const TOK_NEWLINE:     u8 = 14;
pub const TOK_EOF:         u8 = 15;

// =============================================================================
// Token
// =============================================================================
pub struct Token {
    type:  u8,
    text:  [u8; 64],
    value: u64,       // Numeric value (for TOK_NUMBER)
    line:  u32,
}

pub const MAX_TOKENS: usize = 65536;

pub struct TokenList {
    tokens: [Token; 65536],
    count:  usize,
}

// =============================================================================
// Known Instructions
// =============================================================================
fn is_instruction(word: *u8) -> bool {
    let insns: [*u8; 48] = [
        "mov", "movzx", "movsx", "lea",
        "add", "sub", "mul", "imul", "div", "idiv",
        "and", "or", "xor", "not", "neg",
        "shl", "shr", "sar", "rol", "ror",
        "cmp", "test",
        "jmp", "je", "jne", "jz", "jnz", "jg", "jge", "jl", "jle",
        "ja", "jae", "jb", "jbe", "jc", "jnc",
        "call", "ret", "push", "pop",
        "int", "syscall", "iretq", "hlt", "nop",
        "cli", "sti", "rep"
    ];

    for i in 0..48 {
        if string.equal(word, insns[i]) {
            return true;
        }
    }
    return false;
}

fn is_register(word: *u8) -> bool {
    let regs: [*u8; 40] = [
        "rax", "rbx", "rcx", "rdx", "rsi", "rdi", "rsp", "rbp",
        "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15",
        "eax", "ebx", "ecx", "edx", "esi", "edi", "esp", "ebp",
        "ax", "bx", "cx", "dx",
        "al", "bl", "cl", "dl", "ah", "bh", "ch", "dh",
        "cr0", "cr2", "cr3", "cr4"
    ];

    for i in 0..40 {
        if string.equal(word, regs[i]) {
            return true;
        }
    }
    return false;
}

fn is_directive(word: *u8) -> bool {
    let dirs: [*u8; 10] = [
        "section", "global", "extern", "db", "dw", "dd", "dq",
        "resb", "resw", "times"
    ];
    for i in 0..10 {
        if string.equal(word, dirs[i]) {
            return true;
        }
    }
    return false;
}

// =============================================================================
// Tokenizer
// =============================================================================
pub fn tokenize(src: *u8, src_len: usize, out: *mut TokenList) -> void {
    out.*.count = 0;
    let mut pos: usize = 0;
    let mut line: u32 = 1;

    while pos < src_len && out.*.count < MAX_TOKENS {
        let c: u8 = (src + pos).*;

        // Skip whitespace (not newlines)
        if c == ' ' || c == '\t' {
            pos = pos + 1;
            continue;
        }

        // Newline
        if c == '\n' {
            add_token(out, TOK_NEWLINE, "\n", 0, line);
            line = line + 1;
            pos = pos + 1;
            continue;
        }

        if c == '\r' {
            pos = pos + 1;
            continue;
        }

        // Comment (; until end of line)
        if c == ';' {
            while pos < src_len && (src + pos).* != '\n' {
                pos = pos + 1;
            }
            continue;
        }

        // String literal
        if c == '"' {
            pos = pos + 1;
            let mut buf: [u8; 64];
            let mut len: usize = 0;
            while pos < src_len && (src + pos).* != '"' && len < 63 {
                if (src + pos).* == '\\' {
                    pos = pos + 1;
                    if pos < src_len {
                        switch (src + pos).* {
                            case 'n': { buf[len] = '\n'; }
                            case 'r': { buf[len] = '\r'; }
                            case 't': { buf[len] = '\t'; }
                            case '0': { buf[len] = 0; }
                            default:  { buf[len] = (src + pos).*; }
                        }
                    }
                } else {
                    buf[len] = (src + pos).*;
                }
                len = len + 1;
                pos = pos + 1;
            }
            buf[len] = 0;
            if pos < src_len { pos = pos + 1; }  // Skip closing quote
            add_token(out, TOK_STRING, &buf[0], 0, line);
            continue;
        }

        // Single-character tokens
        if c == ',' { add_token(out, TOK_COMMA, ",", 0, line);    pos = pos + 1; continue; }
        if c == '[' { add_token(out, TOK_LBRACKET, "[", 0, line); pos = pos + 1; continue; }
        if c == ']' { add_token(out, TOK_RBRACKET, "]", 0, line); pos = pos + 1; continue; }
        if c == '+' { add_token(out, TOK_PLUS, "+", 0, line);     pos = pos + 1; continue; }
        if c == '-' { add_token(out, TOK_MINUS, "-", 0, line);    pos = pos + 1; continue; }
        if c == '*' { add_token(out, TOK_STAR, "*", 0, line);     pos = pos + 1; continue; }

        // Number
        if string.is_digit(c) || (c == '0' && pos + 1 < src_len && (src + pos + 1).* == 'x') {
            let start: usize = pos;
            let mut buf: [u8; 64];
            let mut len: usize = 0;

            if c == '0' && pos + 1 < src_len && (src + pos + 1).* == 'x' {
                buf[0] = '0'; buf[1] = 'x'; len = 2; pos = pos + 2;
                while pos < src_len && (string.is_digit((src + pos).*) ||
                      ((src + pos).* >= 'a' && (src + pos).* <= 'f') ||
                      ((src + pos).* >= 'A' && (src + pos).* <= 'F')) && len < 63 {
                    buf[len] = (src + pos).*;
                    len = len + 1;
                    pos = pos + 1;
                }
            } else {
                while pos < src_len && string.is_digit((src + pos).*) && len < 63 {
                    buf[len] = (src + pos).*;
                    len = len + 1;
                    pos = pos + 1;
                }
            }
            buf[len] = 0;
            let value: u64 = string.parse_u64(&buf[0]);
            add_token(out, TOK_NUMBER, &buf[0], value, line);
            continue;
        }

        // Identifier (instruction, register, label, directive, symbol)
        if string.is_alpha(c) || c == '_' || c == '.' {
            let mut buf: [u8; 64];
            let mut len: usize = 0;

            while pos < src_len && (string.is_alnum((src + pos).*) ||
                  (src + pos).* == '_' || (src + pos).* == '.') && len < 63 {
                buf[len] = (src + pos).*;
                len = len + 1;
                pos = pos + 1;
            }
            buf[len] = 0;

            // Check for label (colon follows)
            if pos < src_len && (src + pos).* == ':' {
                pos = pos + 1;
                add_token(out, TOK_LABEL, &buf[0], 0, line);
            } else if is_instruction(&buf[0]) {
                add_token(out, TOK_INSTRUCTION, &buf[0], 0, line);
            } else if is_register(&buf[0]) {
                add_token(out, TOK_REGISTER, &buf[0], 0, line);
            } else if is_directive(&buf[0]) {
                add_token(out, TOK_DIRECTIVE, &buf[0], 0, line);
            } else {
                add_token(out, TOK_SYMBOL, &buf[0], 0, line);
            }
            continue;
        }

        // Unknown character — skip
        pos = pos + 1;
    }

    add_token(out, TOK_EOF, "", 0, line);
}

fn add_token(list: *mut TokenList, type: u8, text: *u8, value: u64, line: u32) -> void {
    if list.*.count >= MAX_TOKENS { return; }

    let tok: *mut Token = &mut list.*.tokens[list.*.count];
    tok.*.type = type;
    tok.*.value = value;
    tok.*.line = line;
    string.copy_n(&mut tok.*.text[0], text, 63);
    list.*.count = list.*.count + 1;
}
