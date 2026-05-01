// =============================================================================
// tLang Compiler (tlc) — Parser
// =============================================================================
// Recursive-descent parser. Builds an AST from the token stream.
// =============================================================================

module lang.compiler.parser;

import lang.compiler.lexer;
import lang.compiler.ast;
import lib.core.string;
import lib.io.print;

// =============================================================================
// Parser State
// =============================================================================
pub struct Parser {
    lex:        lexer.Lexer,
    had_error:  bool,
    error_msg:  [u8; 256],
}

pub fn init(p: *mut Parser, src: *u8, len: usize) -> void {
    lexer.init(&mut p.*.lex, src, len);
    p.*.had_error = false;
}

fn error(p: *mut Parser, msg: *u8) -> void {
    p.*.had_error = true;
    let tok: lexer.Token = lexer.peek(&mut p.*.lex);
    print.eprint("Error at line ");
    print.print_u64(cast(u64, tok.line));
    print.eprint(": ");
    print.eprintln(msg);
}

// =============================================================================
// Top-Level Parsing
// =============================================================================
pub fn parse_program(p: *mut Parser) -> *mut ast.ASTNode {
    let program: *mut ast.ASTNode = ast.alloc_node(ast.NODE_PROGRAM, 0);

    while !p.*.had_error {
        let tok: lexer.Token = lexer.peek(&mut p.*.lex);
        if tok.type == lexer.TK_EOF { break; }

        let item: *mut ast.ASTNode = parse_top_level(p);
        if item != null {
            ast.add_child(program, item);
        }
    }

    return program;
}

fn parse_top_level(p: *mut Parser) -> *mut ast.ASTNode {
    let tok: lexer.Token = lexer.peek(&mut p.*.lex);

    // Check for 'pub' modifier
    let mut is_pub: bool = false;
    if tok.type == lexer.TK_PUB {
        lexer.next(&mut p.*.lex);
        is_pub = true;
    }

    let tok2: lexer.Token = lexer.peek(&mut p.*.lex);

    switch tok2.type {
        case lexer.TK_FN:      { return parse_function(p, is_pub); }
        case lexer.TK_STRUCT:  { return parse_struct(p, is_pub); }
        case lexer.TK_ENUM:    { return parse_enum(p, is_pub); }
        case lexer.TK_CONST:   { return parse_const(p, is_pub); }
        case lexer.TK_LET:     { return parse_global_let(p, is_pub); }
        case lexer.TK_IMPL:    { return parse_impl(p); }
        case lexer.TK_IMPORT:  { return parse_import(p); }
        case lexer.TK_MODULE:  { return parse_module(p); }
        default: {
            error(p, "expected top-level declaration");
            lexer.next(&mut p.*.lex);
            return null;
        }
    }
}

// =============================================================================
// Function
// =============================================================================
fn parse_function(p: *mut Parser, is_pub: bool) -> *mut ast.ASTNode {
    lexer.expect(&mut p.*.lex, lexer.TK_FN);  // consume 'fn'

    let name_tok: lexer.Token = lexer.expect(&mut p.*.lex, lexer.TK_IDENT);
    let func: *mut ast.ASTNode = ast.alloc_node(ast.NODE_FUNCTION, name_tok.line);
    string.copy_n(&mut func.*.name[0], &name_tok.text[0], 63);
    func.*.is_pub = is_pub;

    // Parameters
    lexer.expect(&mut p.*.lex, lexer.TK_LPAREN);
    func.*.params = parse_param_list(p);
    lexer.expect(&mut p.*.lex, lexer.TK_RPAREN);

    // Return type
    let arrow: lexer.Token = lexer.peek(&mut p.*.lex);
    if arrow.type == lexer.TK_ARROW {
        lexer.next(&mut p.*.lex);
        func.*.ret_type = parse_type(p);
    }

    // Body
    func.*.body = parse_block(p);

    return func;
}

fn parse_param_list(p: *mut Parser) -> *mut ast.ASTNode {
    let tok: lexer.Token = lexer.peek(&mut p.*.lex);
    if tok.type == lexer.TK_RPAREN { return null; }

    let first: *mut ast.ASTNode = parse_param(p);
    let mut last: *mut ast.ASTNode = first;

    while lexer.peek(&mut p.*.lex).type == lexer.TK_COMMA {
        lexer.next(&mut p.*.lex);
        let param: *mut ast.ASTNode = parse_param(p);
        last.*.next = param;
        last = param;
    }

    return first;
}

fn parse_param(p: *mut Parser) -> *mut ast.ASTNode {
    let name_tok: lexer.Token = lexer.expect(&mut p.*.lex, lexer.TK_IDENT);
    let param: *mut ast.ASTNode = ast.alloc_node(ast.NODE_PARAM, name_tok.line);
    string.copy_n(&mut param.*.name[0], &name_tok.text[0], 63);

    lexer.expect(&mut p.*.lex, lexer.TK_COLON);
    param.*.type_info = parse_type(p);

    return param;
}

// =============================================================================
// Type Parsing
// =============================================================================
fn parse_type(p: *mut Parser) -> ast.TypeInfo {
    let mut info: ast.TypeInfo;
    mem_zero_type(&mut info);

    let tok: lexer.Token = lexer.peek(&mut p.*.lex);

    // Mutability
    if tok.type == lexer.TK_MUT {
        info.is_mut = true;
        lexer.next(&mut p.*.lex);
    }

    let tok2: lexer.Token = lexer.peek(&mut p.*.lex);

    // Pointer
    if tok2.type == lexer.TK_STAR {
        lexer.next(&mut p.*.lex);
        info.kind = ast.TYPE_PTR;
        // Parse inner type (would need heap alloc for recursive types)
        let inner_tok: lexer.Token = lexer.next(&mut p.*.lex);
        string.copy_n(&mut info.name[0], &inner_tok.text[0], 63);
        return info;
    }

    // Array
    if tok2.type == lexer.TK_LBRACKET {
        lexer.next(&mut p.*.lex);
        info.kind = ast.TYPE_ARRAY;
        let inner_tok: lexer.Token = lexer.next(&mut p.*.lex);
        string.copy_n(&mut info.name[0], &inner_tok.text[0], 63);
        lexer.expect(&mut p.*.lex, lexer.TK_SEMI);
        let size_tok: lexer.Token = lexer.expect(&mut p.*.lex, lexer.TK_INT_LIT);
        info.array_size = size_tok.value;
        lexer.expect(&mut p.*.lex, lexer.TK_RBRACKET);
        return info;
    }

    // Simple type name
    let type_tok: lexer.Token = lexer.next(&mut p.*.lex);
    string.copy_n(&mut info.name[0], &type_tok.text[0], 63);

    if string.equal(&info.name[0], "void")  { info.kind = ast.TYPE_VOID; }
    else if string.equal(&info.name[0], "bool")  { info.kind = ast.TYPE_BOOL; }
    else if string.equal(&info.name[0], "u8")    { info.kind = ast.TYPE_U8; }
    else if string.equal(&info.name[0], "u16")   { info.kind = ast.TYPE_U16; }
    else if string.equal(&info.name[0], "u32")   { info.kind = ast.TYPE_U32; }
    else if string.equal(&info.name[0], "u64")   { info.kind = ast.TYPE_U64; }
    else if string.equal(&info.name[0], "i8")    { info.kind = ast.TYPE_I8; }
    else if string.equal(&info.name[0], "i16")   { info.kind = ast.TYPE_I16; }
    else if string.equal(&info.name[0], "i32")   { info.kind = ast.TYPE_I32; }
    else if string.equal(&info.name[0], "i64")   { info.kind = ast.TYPE_I64; }
    else if string.equal(&info.name[0], "usize") { info.kind = ast.TYPE_USIZE; }
    else if string.equal(&info.name[0], "isize") { info.kind = ast.TYPE_ISIZE; }
    else { info.kind = ast.TYPE_STRUCT; }  // User-defined type

    return info;
}

fn mem_zero_type(t: *mut ast.TypeInfo) -> void {
    lib.core.mem.zero(cast(*mut u8, t), sizeof(ast.TypeInfo));
}

// =============================================================================
// Statements
// =============================================================================
fn parse_block(p: *mut Parser) -> *mut ast.ASTNode {
    lexer.expect(&mut p.*.lex, lexer.TK_LBRACE);
    let block: *mut ast.ASTNode = ast.alloc_node(ast.NODE_BLOCK, lexer.peek(&mut p.*.lex).line);

    while !p.*.had_error && lexer.peek(&mut p.*.lex).type != lexer.TK_RBRACE &&
          lexer.peek(&mut p.*.lex).type != lexer.TK_EOF {
        let stmt: *mut ast.ASTNode = parse_statement(p);
        if stmt != null {
            ast.add_child(block, stmt);
        }
    }

    lexer.expect(&mut p.*.lex, lexer.TK_RBRACE);
    return block;
}

fn parse_statement(p: *mut Parser) -> *mut ast.ASTNode {
    let tok: lexer.Token = lexer.peek(&mut p.*.lex);

    switch tok.type {
        case lexer.TK_LET:      { return parse_let(p); }
        case lexer.TK_RETURN:   { return parse_return(p); }
        case lexer.TK_IF:       { return parse_if(p); }
        case lexer.TK_WHILE:    { return parse_while(p); }
        case lexer.TK_FOR:      { return parse_for(p); }
        case lexer.TK_BREAK:    { lexer.next(&mut p.*.lex); lexer.expect(&mut p.*.lex, lexer.TK_SEMI); return ast.alloc_node(ast.NODE_BREAK, tok.line); }
        case lexer.TK_CONTINUE: { lexer.next(&mut p.*.lex); lexer.expect(&mut p.*.lex, lexer.TK_SEMI); return ast.alloc_node(ast.NODE_CONTINUE, tok.line); }
        case lexer.TK_SWITCH:   { return parse_switch(p); }
        case lexer.TK_ASM:      { return parse_asm(p); }
        case lexer.TK_DEFER:    { return parse_defer(p); }
        default: {
            // Expression statement (assignment or call)
            let expr: *mut ast.ASTNode = parse_expression(p);

            // Check for assignment: expr = value;
            if lexer.peek(&mut p.*.lex).type == lexer.TK_ASSIGN {
                lexer.next(&mut p.*.lex);
                let assign: *mut ast.ASTNode = ast.alloc_node(ast.NODE_ASSIGN, expr.*.line);
                assign.*.left = expr;
                assign.*.right = parse_expression(p);
                lexer.expect(&mut p.*.lex, lexer.TK_SEMI);
                return assign;
            }

            lexer.expect(&mut p.*.lex, lexer.TK_SEMI);
            return expr;
        }
    }
}

fn parse_let(p: *mut Parser) -> *mut ast.ASTNode {
    lexer.expect(&mut p.*.lex, lexer.TK_LET);
    let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_LET, lexer.peek(&mut p.*.lex).line);

    if lexer.peek(&mut p.*.lex).type == lexer.TK_MUT {
        node.*.is_mut = true;
        lexer.next(&mut p.*.lex);
    }

    let name_tok: lexer.Token = lexer.expect(&mut p.*.lex, lexer.TK_IDENT);
    string.copy_n(&mut node.*.name[0], &name_tok.text[0], 63);

    // Optional type annotation
    if lexer.peek(&mut p.*.lex).type == lexer.TK_COLON {
        lexer.next(&mut p.*.lex);
        node.*.type_info = parse_type(p);
    }

    // Initializer
    if lexer.peek(&mut p.*.lex).type == lexer.TK_ASSIGN {
        lexer.next(&mut p.*.lex);
        node.*.right = parse_expression(p);
    }

    lexer.expect(&mut p.*.lex, lexer.TK_SEMI);
    return node;
}

fn parse_return(p: *mut Parser) -> *mut ast.ASTNode {
    lexer.expect(&mut p.*.lex, lexer.TK_RETURN);
    let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_RETURN, lexer.peek(&mut p.*.lex).line);

    if lexer.peek(&mut p.*.lex).type != lexer.TK_SEMI {
        node.*.left = parse_expression(p);
    }

    lexer.expect(&mut p.*.lex, lexer.TK_SEMI);
    return node;
}

fn parse_if(p: *mut Parser) -> *mut ast.ASTNode {
    lexer.expect(&mut p.*.lex, lexer.TK_IF);
    let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_IF, lexer.peek(&mut p.*.lex).line);

    node.*.condition = parse_expression(p);
    node.*.body = parse_block(p);

    if lexer.peek(&mut p.*.lex).type == lexer.TK_ELSE {
        lexer.next(&mut p.*.lex);
        if lexer.peek(&mut p.*.lex).type == lexer.TK_IF {
            node.*.else_body = parse_if(p);
        } else {
            node.*.else_body = parse_block(p);
        }
    }

    return node;
}

fn parse_while(p: *mut Parser) -> *mut ast.ASTNode {
    lexer.expect(&mut p.*.lex, lexer.TK_WHILE);
    let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_WHILE, lexer.peek(&mut p.*.lex).line);
    node.*.condition = parse_expression(p);
    node.*.body = parse_block(p);
    return node;
}

fn parse_for(p: *mut Parser) -> *mut ast.ASTNode {
    lexer.expect(&mut p.*.lex, lexer.TK_FOR);
    let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_FOR, lexer.peek(&mut p.*.lex).line);

    let var_tok: lexer.Token = lexer.expect(&mut p.*.lex, lexer.TK_IDENT);
    string.copy_n(&mut node.*.name[0], &var_tok.text[0], 63);

    lexer.expect(&mut p.*.lex, lexer.TK_IN);

    node.*.left = parse_expression(p);  // range start
    lexer.expect(&mut p.*.lex, lexer.TK_DOTDOT);
    node.*.right = parse_expression(p); // range end

    node.*.body = parse_block(p);
    return node;
}

fn parse_switch(p: *mut Parser) -> *mut ast.ASTNode {
    lexer.expect(&mut p.*.lex, lexer.TK_SWITCH);
    let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_SWITCH, lexer.peek(&mut p.*.lex).line);
    node.*.condition = parse_expression(p);

    lexer.expect(&mut p.*.lex, lexer.TK_LBRACE);

    while lexer.peek(&mut p.*.lex).type != lexer.TK_RBRACE &&
          lexer.peek(&mut p.*.lex).type != lexer.TK_EOF {
        let case_node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_CASE, lexer.peek(&mut p.*.lex).line);

        if lexer.peek(&mut p.*.lex).type == lexer.TK_CASE {
            lexer.next(&mut p.*.lex);
            case_node.*.left = parse_expression(p);
        } else if lexer.peek(&mut p.*.lex).type == lexer.TK_DEFAULT {
            lexer.next(&mut p.*.lex);
        }

        lexer.expect(&mut p.*.lex, lexer.TK_COLON);
        case_node.*.body = parse_block(p);
        ast.add_child(node, case_node);
    }

    lexer.expect(&mut p.*.lex, lexer.TK_RBRACE);
    return node;
}

fn parse_asm(p: *mut Parser) -> *mut ast.ASTNode {
    lexer.expect(&mut p.*.lex, lexer.TK_ASM);
    let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_ASM, lexer.peek(&mut p.*.lex).line);

    if lexer.peek(&mut p.*.lex).type == lexer.TK_VOLATILE {
        lexer.next(&mut p.*.lex);
    }

    lexer.expect(&mut p.*.lex, lexer.TK_LBRACE);

    // Read asm body as raw strings until closing brace
    let mut depth: u32 = 1;
    while depth > 0 && lexer.peek(&mut p.*.lex).type != lexer.TK_EOF {
        let tok: lexer.Token = lexer.next(&mut p.*.lex);
        if tok.type == lexer.TK_LBRACE { depth = depth + 1; }
        if tok.type == lexer.TK_RBRACE { depth = depth - 1; }
    }

    return node;
}

fn parse_defer(p: *mut Parser) -> *mut ast.ASTNode {
    lexer.expect(&mut p.*.lex, lexer.TK_DEFER);
    let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_DEFER, lexer.peek(&mut p.*.lex).line);
    node.*.body = parse_statement(p);
    return node;
}

fn parse_struct(p: *mut Parser, is_pub: bool) -> *mut ast.ASTNode {
    lexer.expect(&mut p.*.lex, lexer.TK_STRUCT);
    let name_tok: lexer.Token = lexer.expect(&mut p.*.lex, lexer.TK_IDENT);
    let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_STRUCT_DEF, name_tok.line);
    string.copy_n(&mut node.*.name[0], &name_tok.text[0], 63);
    node.*.is_pub = is_pub;

    lexer.expect(&mut p.*.lex, lexer.TK_LBRACE);
    while lexer.peek(&mut p.*.lex).type != lexer.TK_RBRACE &&
          lexer.peek(&mut p.*.lex).type != lexer.TK_EOF {
        let field: *mut ast.ASTNode = parse_param(p);
        ast.add_child(node, field);
        if lexer.peek(&mut p.*.lex).type == lexer.TK_COMMA {
            lexer.next(&mut p.*.lex);
        }
    }
    lexer.expect(&mut p.*.lex, lexer.TK_RBRACE);

    return node;
}

fn parse_enum(p: *mut Parser, is_pub: bool) -> *mut ast.ASTNode {
    lexer.expect(&mut p.*.lex, lexer.TK_ENUM);
    let name_tok: lexer.Token = lexer.expect(&mut p.*.lex, lexer.TK_IDENT);
    let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_ENUM_DEF, name_tok.line);
    string.copy_n(&mut node.*.name[0], &name_tok.text[0], 63);
    node.*.is_pub = is_pub;

    lexer.expect(&mut p.*.lex, lexer.TK_LBRACE);
    while lexer.peek(&mut p.*.lex).type != lexer.TK_RBRACE {
        let variant: lexer.Token = lexer.expect(&mut p.*.lex, lexer.TK_IDENT);
        let vnode: *mut ast.ASTNode = ast.alloc_node(ast.NODE_IDENT, variant.line);
        string.copy_n(&mut vnode.*.name[0], &variant.text[0], 63);
        ast.add_child(node, vnode);
        if lexer.peek(&mut p.*.lex).type == lexer.TK_COMMA {
            lexer.next(&mut p.*.lex);
        }
    }
    lexer.expect(&mut p.*.lex, lexer.TK_RBRACE);

    return node;
}

fn parse_const(p: *mut Parser, is_pub: bool) -> *mut ast.ASTNode {
    lexer.expect(&mut p.*.lex, lexer.TK_CONST);
    let name_tok: lexer.Token = lexer.expect(&mut p.*.lex, lexer.TK_IDENT);
    let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_CONST, name_tok.line);
    string.copy_n(&mut node.*.name[0], &name_tok.text[0], 63);
    node.*.is_pub = is_pub;

    lexer.expect(&mut p.*.lex, lexer.TK_COLON);
    node.*.type_info = parse_type(p);
    lexer.expect(&mut p.*.lex, lexer.TK_ASSIGN);
    node.*.right = parse_expression(p);
    lexer.expect(&mut p.*.lex, lexer.TK_SEMI);

    return node;
}

fn parse_global_let(p: *mut Parser, is_pub: bool) -> *mut ast.ASTNode {
    let node: *mut ast.ASTNode = parse_let(p);
    if node != null {
        node.*.is_pub = is_pub;
    }
    return node;
}

fn parse_impl(p: *mut Parser) -> *mut ast.ASTNode {
    lexer.expect(&mut p.*.lex, lexer.TK_IMPL);
    let name_tok: lexer.Token = lexer.expect(&mut p.*.lex, lexer.TK_IDENT);
    let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_IMPL, name_tok.line);
    string.copy_n(&mut node.*.name[0], &name_tok.text[0], 63);

    lexer.expect(&mut p.*.lex, lexer.TK_LBRACE);
    while lexer.peek(&mut p.*.lex).type != lexer.TK_RBRACE &&
          lexer.peek(&mut p.*.lex).type != lexer.TK_EOF {
        let mut is_pub: bool = false;
        if lexer.peek(&mut p.*.lex).type == lexer.TK_PUB {
            lexer.next(&mut p.*.lex);
            is_pub = true;
        }
        let method: *mut ast.ASTNode = parse_function(p, is_pub);
        ast.add_child(node, method);
    }
    lexer.expect(&mut p.*.lex, lexer.TK_RBRACE);

    return node;
}

fn parse_import(p: *mut Parser) -> *mut ast.ASTNode {
    lexer.expect(&mut p.*.lex, lexer.TK_IMPORT);
    let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_IMPORT, lexer.peek(&mut p.*.lex).line);

    // Collect dotted module path
    let mut buf: [u8; 128];
    let mut len: usize = 0;

    let first: lexer.Token = lexer.expect(&mut p.*.lex, lexer.TK_IDENT);
    string.copy(&mut buf[0], &first.text[0]);
    len = string.len(&buf[0]);

    while lexer.peek(&mut p.*.lex).type == lexer.TK_DOT {
        lexer.next(&mut p.*.lex);
        buf[len] = '.'; len = len + 1;
        let part: lexer.Token = lexer.expect(&mut p.*.lex, lexer.TK_IDENT);
        string.copy_n(&mut buf[len], &part.text[0], 127 - len);
        len = string.len(&buf[0]);
    }

    string.copy_n(&mut node.*.name[0], &buf[0], 63);
    lexer.expect(&mut p.*.lex, lexer.TK_SEMI);

    return node;
}

fn parse_module(p: *mut Parser) -> *mut ast.ASTNode {
    lexer.expect(&mut p.*.lex, lexer.TK_MODULE);
    let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_MODULE, lexer.peek(&mut p.*.lex).line);

    let mut buf: [u8; 128];
    let mut len: usize = 0;
    let first: lexer.Token = lexer.expect(&mut p.*.lex, lexer.TK_IDENT);
    string.copy(&mut buf[0], &first.text[0]);
    len = string.len(&buf[0]);

    while lexer.peek(&mut p.*.lex).type == lexer.TK_DOT {
        lexer.next(&mut p.*.lex);
        buf[len] = '.'; len = len + 1;
        let part: lexer.Token = lexer.expect(&mut p.*.lex, lexer.TK_IDENT);
        string.copy_n(&mut buf[len], &part.text[0], 127 - len);
        len = string.len(&buf[0]);
    }

    string.copy_n(&mut node.*.name[0], &buf[0], 63);
    lexer.expect(&mut p.*.lex, lexer.TK_SEMI);

    return node;
}

// =============================================================================
// Expressions (Pratt parser / precedence climbing)
// =============================================================================
pub fn parse_expression(p: *mut Parser) -> *mut ast.ASTNode {
    return parse_binary(p, 0);
}

fn precedence(op: u8) -> u8 {
    switch op {
        case lexer.TK_LOR:     { return 1; }
        case lexer.TK_LAND:    { return 2; }
        case lexer.TK_PIPE:    { return 3; }
        case lexer.TK_CARET:   { return 4; }
        case lexer.TK_AMP:     { return 5; }
        case lexer.TK_EQ:      { return 6; }
        case lexer.TK_NE:      { return 6; }
        case lexer.TK_LT:      { return 7; }
        case lexer.TK_LE:      { return 7; }
        case lexer.TK_GT:      { return 7; }
        case lexer.TK_GE:      { return 7; }
        case lexer.TK_LSHIFT:  { return 8; }
        case lexer.TK_RSHIFT:  { return 8; }
        case lexer.TK_PLUS:    { return 9; }
        case lexer.TK_MINUS:   { return 9; }
        case lexer.TK_STAR:    { return 10; }
        case lexer.TK_SLASH:   { return 10; }
        case lexer.TK_PERCENT: { return 10; }
        default:                { return 0; }
    }
}

fn token_to_op(tk: u8) -> u8 {
    switch tk {
        case lexer.TK_PLUS:    { return ast.OP_ADD; }
        case lexer.TK_MINUS:   { return ast.OP_SUB; }
        case lexer.TK_STAR:    { return ast.OP_MUL; }
        case lexer.TK_SLASH:   { return ast.OP_DIV; }
        case lexer.TK_PERCENT: { return ast.OP_MOD; }
        case lexer.TK_AMP:     { return ast.OP_AND; }
        case lexer.TK_PIPE:    { return ast.OP_OR; }
        case lexer.TK_CARET:   { return ast.OP_XOR; }
        case lexer.TK_LSHIFT:  { return ast.OP_SHL; }
        case lexer.TK_RSHIFT:  { return ast.OP_SHR; }
        case lexer.TK_LAND:    { return ast.OP_LAND; }
        case lexer.TK_LOR:     { return ast.OP_LOR; }
        case lexer.TK_EQ:      { return ast.OP_EQ; }
        case lexer.TK_NE:      { return ast.OP_NE; }
        case lexer.TK_LT:      { return ast.OP_LT; }
        case lexer.TK_LE:      { return ast.OP_LE; }
        case lexer.TK_GT:      { return ast.OP_GT; }
        case lexer.TK_GE:      { return ast.OP_GE; }
        default:                { return 0; }
    }
}

fn parse_binary(p: *mut Parser, min_prec: u8) -> *mut ast.ASTNode {
    let mut left: *mut ast.ASTNode = parse_unary(p);

    while true {
        let tok: lexer.Token = lexer.peek(&mut p.*.lex);
        let prec: u8 = precedence(tok.type);
        if prec <= min_prec { break; }

        lexer.next(&mut p.*.lex);
        let op: u8 = token_to_op(tok.type);
        let right: *mut ast.ASTNode = parse_binary(p, prec);

        let bin: *mut ast.ASTNode = ast.alloc_node(ast.NODE_BINARY_OP, tok.line);
        bin.*.op = op;
        bin.*.left = left;
        bin.*.right = right;
        left = bin;
    }

    return left;
}

fn parse_unary(p: *mut Parser) -> *mut ast.ASTNode {
    let tok: lexer.Token = lexer.peek(&mut p.*.lex);

    if tok.type == lexer.TK_MINUS {
        lexer.next(&mut p.*.lex);
        let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_UNARY_OP, tok.line);
        node.*.op = ast.OP_NEG;
        node.*.left = parse_unary(p);
        return node;
    }

    if tok.type == lexer.TK_BANG {
        lexer.next(&mut p.*.lex);
        let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_UNARY_OP, tok.line);
        node.*.op = ast.OP_NOT;
        node.*.left = parse_unary(p);
        return node;
    }

    if tok.type == lexer.TK_AMP {
        lexer.next(&mut p.*.lex);
        let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_ADDR_OF, tok.line);
        node.*.left = parse_unary(p);
        return node;
    }

    return parse_postfix(p);
}

fn parse_postfix(p: *mut Parser) -> *mut ast.ASTNode {
    let mut node: *mut ast.ASTNode = parse_primary(p);

    while true {
        let tok: lexer.Token = lexer.peek(&mut p.*.lex);

        if tok.type == lexer.TK_DOT {
            lexer.next(&mut p.*.lex);
            // .* is dereference, .name is field access
            if lexer.peek(&mut p.*.lex).type == lexer.TK_STAR {
                lexer.next(&mut p.*.lex);
                let deref: *mut ast.ASTNode = ast.alloc_node(ast.NODE_DEREF, tok.line);
                deref.*.left = node;
                node = deref;
            } else {
                let field_tok: lexer.Token = lexer.expect(&mut p.*.lex, lexer.TK_IDENT);
                let field: *mut ast.ASTNode = ast.alloc_node(ast.NODE_FIELD_ACCESS, tok.line);
                string.copy_n(&mut field.*.name[0], &field_tok.text[0], 63);
                field.*.left = node;
                node = field;
            }
        } else if tok.type == lexer.TK_LBRACKET {
            lexer.next(&mut p.*.lex);
            let index: *mut ast.ASTNode = ast.alloc_node(ast.NODE_INDEX, tok.line);
            index.*.left = node;
            index.*.right = parse_expression(p);
            lexer.expect(&mut p.*.lex, lexer.TK_RBRACKET);
            node = index;
        } else if tok.type == lexer.TK_LPAREN {
            lexer.next(&mut p.*.lex);
            let call: *mut ast.ASTNode = ast.alloc_node(ast.NODE_CALL, tok.line);
            call.*.left = node;
            // Parse arguments
            if lexer.peek(&mut p.*.lex).type != lexer.TK_RPAREN {
                let arg: *mut ast.ASTNode = parse_expression(p);
                ast.add_child(call, arg);
                while lexer.peek(&mut p.*.lex).type == lexer.TK_COMMA {
                    lexer.next(&mut p.*.lex);
                    let arg2: *mut ast.ASTNode = parse_expression(p);
                    ast.add_child(call, arg2);
                }
            }
            lexer.expect(&mut p.*.lex, lexer.TK_RPAREN);
            node = call;
        } else {
            break;
        }
    }

    return node;
}

fn parse_primary(p: *mut Parser) -> *mut ast.ASTNode {
    let tok: lexer.Token = lexer.next(&mut p.*.lex);

    switch tok.type {
        case lexer.TK_INT_LIT: {
            let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_INT_LIT, tok.line);
            node.*.int_val = tok.value;
            return node;
        }
        case lexer.TK_STR_LIT: {
            let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_STR_LIT, tok.line);
            string.copy_n(&mut node.*.str_val[0], &tok.text[0], 255);
            return node;
        }
        case lexer.TK_TRUE: {
            let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_BOOL_LIT, tok.line);
            node.*.bool_val = true;
            return node;
        }
        case lexer.TK_FALSE: {
            let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_BOOL_LIT, tok.line);
            node.*.bool_val = false;
            return node;
        }
        case lexer.TK_NULL: {
            let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_INT_LIT, tok.line);
            node.*.int_val = 0;
            return node;
        }
        case lexer.TK_IDENT: {
            let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_IDENT, tok.line);
            string.copy_n(&mut node.*.name[0], &tok.text[0], 63);
            return node;
        }
        case lexer.TK_CAST: {
            let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_CAST, tok.line);
            lexer.expect(&mut p.*.lex, lexer.TK_LPAREN);
            node.*.type_info = parse_type(p);
            lexer.expect(&mut p.*.lex, lexer.TK_COMMA);
            node.*.left = parse_expression(p);
            lexer.expect(&mut p.*.lex, lexer.TK_RPAREN);
            return node;
        }
        case lexer.TK_SIZEOF: {
            let node: *mut ast.ASTNode = ast.alloc_node(ast.NODE_SIZEOF, tok.line);
            lexer.expect(&mut p.*.lex, lexer.TK_LPAREN);
            node.*.type_info = parse_type(p);
            lexer.expect(&mut p.*.lex, lexer.TK_RPAREN);
            return node;
        }
        case lexer.TK_LPAREN: {
            let expr: *mut ast.ASTNode = parse_expression(p);
            lexer.expect(&mut p.*.lex, lexer.TK_RPAREN);
            return expr;
        }
        default: {
            error(p, "unexpected token in expression");
            return ast.alloc_node(ast.NODE_INT_LIT, tok.line);
        }
    }
}
