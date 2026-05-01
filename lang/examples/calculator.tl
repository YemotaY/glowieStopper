// =============================================================================
// glowieStopper Example: GUI Calculator
// =============================================================================
// A simple GUI calculator using the glowieStopper widget toolkit.
// Demonstrates window creation, buttons, labels, and event handling.
// =============================================================================

module examples.calculator;

import gui.wm.window;
import gui.render.canvas;
import gui.widgets.button;
import gui.widgets.label;
import gui.widgets.textbox;
import gui.event.event;
import lib.core.string;
import lib.io.print;

const NUM_BUTTONS: u32 = 16;

struct Calculator {
    win_id:     u32,
    display:    textbox.TextBox,
    buttons:    [button.Button; 16],  // 0-9, +, -, *, /, =, C
    accumulator: i64,
    current:     i64,
    op:          u8,  // '+', '-', '*', '/', 0=none
    new_input:   bool,
}

fn init(calc: *mut Calculator) -> void {
    calc.*.win_id = window.create("Calculator", 100, 100, 200, 280);
    calc.*.accumulator = 0;
    calc.*.current = 0;
    calc.*.op = 0;
    calc.*.new_input = true;

    // Display
    textbox.create(&mut calc.*.display, 10, 10, 180, 30);
    textbox.set_text(&mut calc.*.display, "0");

    // Number buttons (7 8 9 / 4 5 6 * 1 2 3 - 0 C = +)
    let labels: [u8; 16] = ['7', '8', '9', '/', '4', '5', '6', '*',
                              '1', '2', '3', '-', '0', 'C', '=', '+'];

    let mut i: u32 = 0;
    while i < NUM_BUTTONS {
        let row: u32 = i / 4;
        let col: u32 = i % 4;
        let x: u32 = 10 + col * 47;
        let y: u32 = 50 + row * 52;

        let mut lbl: [u8; 2];
        lbl[0] = labels[i];
        lbl[1] = 0;

        button.create(&mut calc.*.buttons[i], x, y, 42, 46, &lbl[0]);
        i = i + 1;
    }
}

fn handle_button(calc: *mut Calculator, index: u32) -> void {
    let labels: [u8; 16] = ['7', '8', '9', '/', '4', '5', '6', '*',
                              '1', '2', '3', '-', '0', 'C', '=', '+'];
    let ch: u8 = labels[index];

    if ch >= '0' && ch <= '9' {
        if calc.*.new_input {
            calc.*.current = 0;
            calc.*.new_input = false;
        }
        calc.*.current = calc.*.current * 10 + cast(i64, ch - '0');
        let mut buf: [u8; 32];
        string.from_i64(&mut buf[0], 32, calc.*.current);
        textbox.set_text(&mut calc.*.display, &buf[0]);
    }
    else if ch == 'C' {
        calc.*.accumulator = 0;
        calc.*.current = 0;
        calc.*.op = 0;
        calc.*.new_input = true;
        textbox.set_text(&mut calc.*.display, "0");
    }
    else if ch == '=' {
        calc.*.accumulator = compute(calc.*.accumulator, calc.*.current, calc.*.op);
        calc.*.op = 0;
        calc.*.current = calc.*.accumulator;
        calc.*.new_input = true;
        let mut buf: [u8; 32];
        string.from_i64(&mut buf[0], 32, calc.*.accumulator);
        textbox.set_text(&mut calc.*.display, &buf[0]);
    }
    else {
        // Operator: +, -, *, /
        if calc.*.op != 0 {
            calc.*.accumulator = compute(calc.*.accumulator, calc.*.current, calc.*.op);
        } else {
            calc.*.accumulator = calc.*.current;
        }
        calc.*.op = ch;
        calc.*.new_input = true;
    }
}

fn compute(a: i64, b: i64, op: u8) -> i64 {
    if op == '+' { return a + b; }
    if op == '-' { return a - b; }
    if op == '*' { return a * b; }
    if op == '/' {
        if b != 0 { return a / b; }
        return 0;
    }
    return b;
}

pub fn main() -> i32 {
    let mut calc: Calculator;
    init(&mut calc);

    print.println("GUI Calculator running...");

    // Event loop
    let mut running: bool = true;
    while running {
        let mut evt: event.GUIEvent;
        while window.pop_event(calc.win_id, &mut evt) {
            if evt.type == event.EVT_CLOSE {
                running = false;
            }
            else if evt.type == event.EVT_MOUSE_DOWN {
                let mut i: u32 = 0;
                while i < NUM_BUTTONS {
                    if button.handle_event(&mut calc.buttons[i], &evt) {
                        handle_button(&mut calc, i);
                    }
                    i = i + 1;
                }
            }
        }
    }

    return 0;
}
