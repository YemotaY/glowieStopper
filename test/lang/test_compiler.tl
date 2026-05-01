// =============================================================================
// glowieStopper Tests — Compiler (tLang Lexer + Parser)
// =============================================================================

module test.lang.test_compiler;

import test.framework.test;
import lang.compiler.lexer;
import lang.compiler.parser;
import lang.compiler.ast;
import lib.core.string;

pub fn run() -> void {
    test_lexer();
    test_parser();
}

fn test_lexer() -> void {
    test.begin("tLang Lexer");

    // Lex a simple function
    let src: *u8 = "fn main() -> i32 { return 42; }";
    let mut lex: lexer.Lexer;
    lexer.init(&mut lex, src, string.len(src));

    let t1: lexer.Token = lexer.next(&mut lex);
    test.assert_eq_u8(t1.type, lexer.TK_FN, "token 1 is 'fn'");

    let t2: lexer.Token = lexer.next(&mut lex);
    test.assert_eq_u8(t2.type, lexer.TK_IDENT, "token 2 is identifier");
    test.assert_eq_str(&t2.text[0], "main", "token 2 text is 'main'");

    let t3: lexer.Token = lexer.next(&mut lex);
    test.assert_eq_u8(t3.type, lexer.TK_LPAREN, "token 3 is '('");

    let t4: lexer.Token = lexer.next(&mut lex);
    test.assert_eq_u8(t4.type, lexer.TK_RPAREN, "token 4 is ')'");

    let t5: lexer.Token = lexer.next(&mut lex);
    test.assert_eq_u8(t5.type, lexer.TK_ARROW, "token 5 is '->'");

    let t6: lexer.Token = lexer.next(&mut lex);
    test.assert_eq_u8(t6.type, lexer.TK_IDENT, "token 6 is 'i32'");

    let t7: lexer.Token = lexer.next(&mut lex);
    test.assert_eq_u8(t7.type, lexer.TK_LBRACE, "token 7 is '{'");

    let t8: lexer.Token = lexer.next(&mut lex);
    test.assert_eq_u8(t8.type, lexer.TK_RETURN, "token 8 is 'return'");

    let t9: lexer.Token = lexer.next(&mut lex);
    test.assert_eq_u8(t9.type, lexer.TK_INT_LIT, "token 9 is integer");
    test.assert_eq_u64(t9.value, 42, "token 9 value is 42");

    // Test hex literal
    let hex_src: *u8 = "0xFF00";
    let mut hex_lex: lexer.Lexer;
    lexer.init(&mut hex_lex, hex_src, string.len(hex_src));
    let hex_tok: lexer.Token = lexer.next(&mut hex_lex);
    test.assert_eq_u64(hex_tok.value, 0xFF00, "hex literal 0xFF00");

    // Test string literal
    let str_src: *u8 = "\"hello\\n\"";
    let mut str_lex: lexer.Lexer;
    lexer.init(&mut str_lex, str_src, string.len(str_src));
    let str_tok: lexer.Token = lexer.next(&mut str_lex);
    test.assert_eq_u8(str_tok.type, lexer.TK_STR_LIT, "string literal token");

    test.end();
}

fn test_parser() -> void {
    test.begin("tLang Parser");

    ast.reset_pool();

    let src: *u8 = "fn add(a: i32, b: i32) -> i32 { return a + b; }";
    let mut p: parser.Parser;
    parser.init(&mut p, src, string.len(src));

    let program: *mut ast.ASTNode = parser.parse_program(&mut p);
    test.assert_not_null(cast(*u8, program), "program node exists");
    test.assert_eq_u8(program.*.type, ast.NODE_PROGRAM, "root is PROGRAM node");

    let func: *mut ast.ASTNode = program.*.children;
    test.assert_not_null(cast(*u8, func), "function node exists");
    test.assert_eq_u8(func.*.type, ast.NODE_FUNCTION, "child is FUNCTION node");
    test.assert_eq_str(&func.*.name[0], "add", "function name is 'add'");

    // Check params
    let param1: *mut ast.ASTNode = func.*.params;
    test.assert_not_null(cast(*u8, param1), "param 1 exists");
    test.assert_eq_str(&param1.*.name[0], "a", "param 1 name is 'a'");

    let param2: *mut ast.ASTNode = param1.*.next;
    test.assert_not_null(cast(*u8, param2), "param 2 exists");
    test.assert_eq_str(&param2.*.name[0], "b", "param 2 name is 'b'");

    // Check body
    let body: *mut ast.ASTNode = func.*.body;
    test.assert_not_null(cast(*u8, body), "body exists");
    test.assert_eq_u8(body.*.type, ast.NODE_BLOCK, "body is BLOCK node");

    // Return statement
    let ret: *mut ast.ASTNode = body.*.children;
    test.assert_not_null(cast(*u8, ret), "return statement exists");
    test.assert_eq_u8(ret.*.type, ast.NODE_RETURN, "first stmt is RETURN");

    test.assert_false(p.had_error, "no parse errors");

    test.end();
}
