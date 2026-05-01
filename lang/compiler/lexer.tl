// =============================================================================
// tLang Compiler (tlc) — Lexer
// =============================================================================
// Tokenizes tLang source into a token stream for the parser.
// =============================================================================

module lang.compiler.lexer;

import lib.core.string;
import lib.core.mem;

// =============================================================================
// Token Types
// =============================================================================
pub const TK_EOF:        u8 = 0;
pub const TK_IDENT:      u8 = 1;
pub const TK_INT_LIT:    u8 = 2;
pub const TK_STR_LIT:    u8 = 3;
pub const TK_CHAR_LIT:   u8 = 4;
pub const TK_BOOL_LIT:   u8 = 5;

// Keywords
pub const TK_FN:         u8 = 10;
pub const TK_LET:        u8 = 11;
pub const TK_MUT:        u8 = 12;
pub const TK_CONST:      u8 = 13;
pub const TK_PUB:        u8 = 14;
pub const TK_RETURN:     u8 = 15;
pub const TK_IF:         u8 = 16;
pub const TK_ELSE:       u8 = 17;
pub const TK_WHILE:      u8 = 18;
pub const TK_FOR:        u8 = 19;
pub const TK_IN:         u8 = 20;
pub const TK_BREAK:      u8 = 21;
pub const TK_CONTINUE:   u8 = 22;
pub const TK_STRUCT:     u8 = 23;
pub const TK_ENUM:       u8 = 24;
pub const TK_IMPL:       u8 = 25;
pub const TK_IMPORT:     u8 = 26;
pub const TK_MODULE:     u8 = 27;
pub const TK_SWITCH:     u8 = 28;
pub const TK_CASE:       u8 = 29;
pub const TK_DEFAULT:    u8 = 30;
pub const TK_AS:         u8 = 31;
pub const TK_CAST:       u8 = 32;
pub const TK_SIZEOF:     u8 = 33;
pub const TK_NULL:       u8 = 34;
pub const TK_TRUE:       u8 = 35;
pub const TK_FALSE:      u8 = 36;
pub const TK_ASM:        u8 = 37;
pub const TK_VOLATILE:   u8 = 38;
pub const TK_DEFER:      u8 = 39;
pub const TK_LOOP:       u8 = 40;
pub const TK_UNION:      u8 = 41;

// Punctuation
pub const TK_LPAREN:     u8 = 50;   // (
pub const TK_RPAREN:     u8 = 51;   // )
pub const TK_LBRACE:     u8 = 52;   // {
pub const TK_RBRACE:     u8 = 53;   // }
pub const TK_LBRACKET:   u8 = 54;   // [
pub const TK_RBRACKET:   u8 = 55;   // ]
pub const TK_SEMI:       u8 = 56;   // ;
pub const TK_COLON:      u8 = 57;   // :
pub const TK_COMMA:      u8 = 58;   // ,
pub const TK_DOT:        u8 = 59;   // .
pub const TK_ARROW:      u8 = 60;   // ->
pub const TK_DOTDOT:     u8 = 61;   // ..

// Operators
pub const TK_PLUS:       u8 = 70;
pub const TK_MINUS:      u8 = 71;
pub const TK_STAR:       u8 = 72;
pub const TK_SLASH:      u8 = 73;
pub const TK_PERCENT:    u8 = 74;
pub const TK_AMP:        u8 = 75;   // &
pub const TK_PIPE:       u8 = 76;   // |
pub const TK_CARET:      u8 = 77;   // ^
pub const TK_TILDE:      u8 = 78;   // ~
pub const TK_BANG:       u8 = 79;   // !
pub const TK_LSHIFT:     u8 = 80;   // <<
pub const TK_RSHIFT:     u8 = 81;   // >>
pub const TK_LAND:       u8 = 82;   // &&
pub const TK_LOR:        u8 = 83;   // ||
pub const TK_EQ:         u8 = 84;   // ==
pub const TK_NE:         u8 = 85;   // !=
pub const TK_LT:         u8 = 86;   // <
pub const TK_LE:         u8 = 87;   // <=
pub const TK_GT:         u8 = 88;   // >
pub const TK_GE:         u8 = 89;   // >=
pub const TK_ASSIGN:     u8 = 90;   // =
pub const TK_AT:         u8 = 91;   // @

// =============================================================================
// Token
// =============================================================================
pub struct Token {
    type:  u8,
    text:  [u8; 128],
    value: u64,
    line:  u32,
    col:   u32,
}

// =============================================================================
// Lexer State
// =============================================================================
pub struct Lexer {
    src:    *u8,
    len:    usize,
    pos:    usize,
    line:   u32,
    col:    u32,
    // Lookahead
    current: Token,
    peeked:  bool,
}

pub fn init(lex: *mut Lexer, src: *u8, len: usize) -> void {
    lex.*.src = src;
    lex.*.len = len;
    lex.*.pos = 0;
    lex.*.line = 1;
    lex.*.col = 1;
    lex.*.peeked = false;
}

// =============================================================================
// Keyword Lookup
// =============================================================================
struct Keyword {
    text:  *u8,
    token: u8,
}

fn keyword_lookup(word: *u8) -> u8 {
    let kws: [Keyword; 22] = [
        Keyword { text: "fn",       token: TK_FN },
        Keyword { text: "let",      token: TK_LET },
        Keyword { text: "mut",      token: TK_MUT },
        Keyword { text: "const",    token: TK_CONST },
        Keyword { text: "pub",      token: TK_PUB },
        Keyword { text: "return",   token: TK_RETURN },
        Keyword { text: "if",       token: TK_IF },
        Keyword { text: "else",     token: TK_ELSE },
        Keyword { text: "while",    token: TK_WHILE },
        Keyword { text: "for",      token: TK_FOR },
        Keyword { text: "in",       token: TK_IN },
        Keyword { text: "break",    token: TK_BREAK },
        Keyword { text: "continue", token: TK_CONTINUE },
        Keyword { text: "struct",   token: TK_STRUCT },
        Keyword { text: "enum",     token: TK_ENUM },
        Keyword { text: "impl",     token: TK_IMPL },
        Keyword { text: "import",   token: TK_IMPORT },
        Keyword { text: "module",   token: TK_MODULE },
        Keyword { text: "switch",   token: TK_SWITCH },
        Keyword { text: "case",     token: TK_CASE },
        Keyword { text: "default",  token: TK_DEFAULT },
        Keyword { text: "cast",     token: TK_CAST },
    ];

    for i in 0..22 {
        if string.equal(word, kws[i].text) {
            return kws[i].token;
        }
    }

    if string.equal(word, "true")     { return TK_TRUE; }
    if string.equal(word, "false")    { return TK_FALSE; }
    if string.equal(word, "null")     { return TK_NULL; }
    if string.equal(word, "sizeof")   { return TK_SIZEOF; }
    if string.equal(word, "asm")      { return TK_ASM; }
    if string.equal(word, "volatile") { return TK_VOLATILE; }
    if string.equal(word, "defer")    { return TK_DEFER; }
    if string.equal(word, "loop")     { return TK_LOOP; }
    if string.equal(word, "union")    { return TK_UNION; }

    return TK_IDENT;
}

// =============================================================================
// Next Token
// =============================================================================
pub fn next(lex: *mut Lexer) -> Token {
    if lex.*.peeked {
        lex.*.peeked = false;
        return lex.*.current;
    }

    return scan(lex);
}

pub fn peek(lex: *mut Lexer) -> Token {
    if !lex.*.peeked {
        lex.*.current = scan(lex);
        lex.*.peeked = true;
    }
    return lex.*.current;
}

pub fn expect(lex: *mut Lexer, expected: u8) -> Token {
    let tok: Token = next(lex);
    // In a real compiler, this would emit a proper diagnostic
    return tok;
}

fn scan(lex: *mut Lexer) -> Token {
    skip_whitespace_and_comments(lex);

    if lex.*.pos >= lex.*.len {
        return make_token(TK_EOF, "", 0, lex.*.line, lex.*.col);
    }

    let c: u8 = char_at(lex, 0);
    let start_line: u32 = lex.*.line;
    let start_col: u32 = lex.*.col;

    // String literal
    if c == '"' {
        return scan_string(lex);
    }

    // Char literal
    if c == '\'' {
        return scan_char(lex);
    }

    // Number
    if string.is_digit(c) {
        return scan_number(lex);
    }

    // Identifier / keyword
    if string.is_alpha(c) || c == '_' {
        return scan_ident(lex);
    }

    // Two-character tokens
    if c == '-' && peek_char(lex, 1) == '>' { advance(lex, 2); return make_token(TK_ARROW, "->", 0, start_line, start_col); }
    if c == '.' && peek_char(lex, 1) == '.' { advance(lex, 2); return make_token(TK_DOTDOT, "..", 0, start_line, start_col); }
    if c == '=' && peek_char(lex, 1) == '=' { advance(lex, 2); return make_token(TK_EQ, "==", 0, start_line, start_col); }
    if c == '!' && peek_char(lex, 1) == '=' { advance(lex, 2); return make_token(TK_NE, "!=", 0, start_line, start_col); }
    if c == '<' && peek_char(lex, 1) == '=' { advance(lex, 2); return make_token(TK_LE, "<=", 0, start_line, start_col); }
    if c == '>' && peek_char(lex, 1) == '=' { advance(lex, 2); return make_token(TK_GE, ">=", 0, start_line, start_col); }
    if c == '<' && peek_char(lex, 1) == '<' { advance(lex, 2); return make_token(TK_LSHIFT, "<<", 0, start_line, start_col); }
    if c == '>' && peek_char(lex, 1) == '>' { advance(lex, 2); return make_token(TK_RSHIFT, ">>", 0, start_line, start_col); }
    if c == '&' && peek_char(lex, 1) == '&' { advance(lex, 2); return make_token(TK_LAND, "&&", 0, start_line, start_col); }
    if c == '|' && peek_char(lex, 1) == '|' { advance(lex, 2); return make_token(TK_LOR, "||", 0, start_line, start_col); }

    // Single-character tokens
    advance(lex, 1);
    switch c {
        case '(': { return make_token(TK_LPAREN, "(", 0, start_line, start_col); }
        case ')': { return make_token(TK_RPAREN, ")", 0, start_line, start_col); }
        case '{': { return make_token(TK_LBRACE, "{", 0, start_line, start_col); }
        case '}': { return make_token(TK_RBRACE, "}", 0, start_line, start_col); }
        case '[': { return make_token(TK_LBRACKET, "[", 0, start_line, start_col); }
        case ']': { return make_token(TK_RBRACKET, "]", 0, start_line, start_col); }
        case ';': { return make_token(TK_SEMI, ";", 0, start_line, start_col); }
        case ':': { return make_token(TK_COLON, ":", 0, start_line, start_col); }
        case ',': { return make_token(TK_COMMA, ",", 0, start_line, start_col); }
        case '.': { return make_token(TK_DOT, ".", 0, start_line, start_col); }
        case '+': { return make_token(TK_PLUS, "+", 0, start_line, start_col); }
        case '-': { return make_token(TK_MINUS, "-", 0, start_line, start_col); }
        case '*': { return make_token(TK_STAR, "*", 0, start_line, start_col); }
        case '/': { return make_token(TK_SLASH, "/", 0, start_line, start_col); }
        case '%': { return make_token(TK_PERCENT, "%", 0, start_line, start_col); }
        case '&': { return make_token(TK_AMP, "&", 0, start_line, start_col); }
        case '|': { return make_token(TK_PIPE, "|", 0, start_line, start_col); }
        case '^': { return make_token(TK_CARET, "^", 0, start_line, start_col); }
        case '~': { return make_token(TK_TILDE, "~", 0, start_line, start_col); }
        case '!': { return make_token(TK_BANG, "!", 0, start_line, start_col); }
        case '=': { return make_token(TK_ASSIGN, "=", 0, start_line, start_col); }
        case '<': { return make_token(TK_LT, "<", 0, start_line, start_col); }
        case '>': { return make_token(TK_GT, ">", 0, start_line, start_col); }
        case '@': { return make_token(TK_AT, "@", 0, start_line, start_col); }
        default:  { return make_token(TK_EOF, "", 0, start_line, start_col); }
    }
}

// =============================================================================
// Scanning Helpers
// =============================================================================
fn scan_ident(lex: *mut Lexer) -> Token {
    let start: usize = lex.*.pos;
    let start_col: u32 = lex.*.col;

    while lex.*.pos < lex.*.len &&
          (string.is_alnum(char_at(lex, 0)) || char_at(lex, 0) == '_') {
        advance(lex, 1);
    }

    let mut buf: [u8; 128];
    let len: usize = lex.*.pos - start;
    let copy_len: usize = if len > 127 { 127 } else { len };
    mem.copy(&mut buf[0], lex.*.src + start, copy_len);
    buf[copy_len] = 0;

    let tk_type: u8 = keyword_lookup(&buf[0]);
    return make_token(tk_type, &buf[0], 0, lex.*.line, start_col);
}

fn scan_number(lex: *mut Lexer) -> Token {
    let start: usize = lex.*.pos;
    let start_col: u32 = lex.*.col;

    // Check hex
    if char_at(lex, 0) == '0' && lex.*.pos + 1 < lex.*.len &&
       (peek_char(lex, 1) == 'x' || peek_char(lex, 1) == 'X') {
        advance(lex, 2);
        while lex.*.pos < lex.*.len &&
              (string.is_digit(char_at(lex, 0)) ||
               (char_at(lex, 0) >= 'a' && char_at(lex, 0) <= 'f') ||
               (char_at(lex, 0) >= 'A' && char_at(lex, 0) <= 'F')) {
            advance(lex, 1);
        }
    } else {
        while lex.*.pos < lex.*.len && string.is_digit(char_at(lex, 0)) {
            advance(lex, 1);
        }
    }

    let mut buf: [u8; 128];
    let len: usize = lex.*.pos - start;
    let copy_len: usize = if len > 127 { 127 } else { len };
    mem.copy(&mut buf[0], lex.*.src + start, copy_len);
    buf[copy_len] = 0;

    let value: u64 = string.parse_u64(&buf[0]);
    return make_token(TK_INT_LIT, &buf[0], value, lex.*.line, start_col);
}

fn scan_string(lex: *mut Lexer) -> Token {
    advance(lex, 1);  // Skip opening "
    let start_col: u32 = lex.*.col;

    let mut buf: [u8; 128];
    let mut len: usize = 0;

    while lex.*.pos < lex.*.len && char_at(lex, 0) != '"' {
        if char_at(lex, 0) == '\\' {
            advance(lex, 1);
            if lex.*.pos < lex.*.len && len < 127 {
                switch char_at(lex, 0) {
                    case 'n':  { buf[len] = '\n'; }
                    case 'r':  { buf[len] = '\r'; }
                    case 't':  { buf[len] = '\t'; }
                    case '\\': { buf[len] = '\\'; }
                    case '"':  { buf[len] = '"'; }
                    case '0':  { buf[len] = 0; }
                    default:   { buf[len] = char_at(lex, 0); }
                }
                len = len + 1;
                advance(lex, 1);
            }
        } else {
            if len < 127 {
                buf[len] = char_at(lex, 0);
                len = len + 1;
            }
            advance(lex, 1);
        }
    }

    if lex.*.pos < lex.*.len { advance(lex, 1); }  // Skip closing "
    buf[len] = 0;

    return make_token(TK_STR_LIT, &buf[0], 0, lex.*.line, start_col);
}

fn scan_char(lex: *mut Lexer) -> Token {
    advance(lex, 1);  // Skip '
    let start_col: u32 = lex.*.col;
    let mut val: u8 = 0;

    if lex.*.pos < lex.*.len {
        if char_at(lex, 0) == '\\' {
            advance(lex, 1);
            switch char_at(lex, 0) {
                case 'n':  { val = '\n'; }
                case 'r':  { val = '\r'; }
                case 't':  { val = '\t'; }
                case '0':  { val = 0; }
                default:   { val = char_at(lex, 0); }
            }
        } else {
            val = char_at(lex, 0);
        }
        advance(lex, 1);
    }

    if lex.*.pos < lex.*.len && char_at(lex, 0) == '\'' {
        advance(lex, 1);
    }

    let mut buf: [u8; 4];
    buf[0] = val; buf[1] = 0;
    return make_token(TK_CHAR_LIT, &buf[0], cast(u64, val), lex.*.line, start_col);
}

fn skip_whitespace_and_comments(lex: *mut Lexer) -> void {
    while lex.*.pos < lex.*.len {
        let c: u8 = char_at(lex, 0);

        if c == ' ' || c == '\t' || c == '\r' {
            advance(lex, 1);
        } else if c == '\n' {
            advance(lex, 1);
            lex.*.line = lex.*.line + 1;
            lex.*.col = 1;
        } else if c == '/' && peek_char(lex, 1) == '/' {
            // Line comment
            while lex.*.pos < lex.*.len && char_at(lex, 0) != '\n' {
                advance(lex, 1);
            }
        } else if c == '/' && peek_char(lex, 1) == '*' {
            // Block comment
            advance(lex, 2);
            while lex.*.pos + 1 < lex.*.len {
                if char_at(lex, 0) == '*' && peek_char(lex, 1) == '/' {
                    advance(lex, 2);
                    break;
                }
                if char_at(lex, 0) == '\n' {
                    lex.*.line = lex.*.line + 1;
                    lex.*.col = 0;
                }
                advance(lex, 1);
            }
        } else {
            break;
        }
    }
}

fn char_at(lex: *Lexer, offset: usize) -> u8 {
    if lex.*.pos + offset >= lex.*.len { return 0; }
    return (lex.*.src + lex.*.pos + offset).*;
}

fn peek_char(lex: *Lexer, offset: usize) -> u8 {
    return char_at(lex, offset);
}

fn advance(lex: *mut Lexer, n: usize) -> void {
    lex.*.pos = lex.*.pos + n;
    lex.*.col = lex.*.col + cast(u32, n);
}

fn make_token(type: u8, text: *u8, value: u64, line: u32, col: u32) -> Token {
    let mut tok: Token;
    tok.type = type;
    tok.value = value;
    tok.line = line;
    tok.col = col;
    string.copy_n(&mut tok.text[0], text, 127);
    return tok;
}
