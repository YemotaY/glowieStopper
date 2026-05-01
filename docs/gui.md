# GUI Programming Guide

## Overview

glowieStopper provides a windowed GUI system with a compositor, window manager,
and widget toolkit. All rendering is software-based using a VESA linear
framebuffer (1024×768, 32bpp).

## Architecture

```
┌─────────────┐
│  Widgets    │  Buttons, TextBoxes, Labels, Panels
├─────────────┤
│  Window Mgr │  Create/destroy/focus windows, event dispatch
├─────────────┤
│  Compositor │  Double-buffered compositing, dirty rects
├─────────────┤
│  Canvas     │  2D drawing primitives (rect, line, circle, text)
├─────────────┤
│  Framebuffer│  Raw pixel access to VESA LFB
└─────────────┘
```

## Creating a Window

```tl
import gui.wm.window;
import gui.event.event;

pub fn main() -> i32 {
    let win: u32 = window.create("My App", 100, 100, 400, 300);

    let mut running: bool = true;
    while running {
        let mut evt: event.GUIEvent;
        while window.pop_event(win, &mut evt) {
            if evt.type == event.EVT_CLOSE {
                running = false;
            }
            // Handle other events...
        }
    }

    window.destroy(win);
    return 0;
}
```

## Drawing with Canvas

```tl
import gui.render.canvas;

fn draw(c: *mut canvas.Canvas) -> void {
    canvas.clear(c, 0xFFFFFFFF);                    // White background
    canvas.fill_rect(c, 10, 10, 100, 50, 0xFF0000FF); // Blue rectangle
    canvas.draw_rect(c, 10, 10, 100, 50, 0xFF000000); // Black border
    canvas.draw_line(c, 0, 0, 100, 100, 0xFFFF0000);  // Red diagonal
    canvas.draw_text(c, 20, 70, "Hello GUI!", 0xFF000000);
}
```

## Using Widgets

### Button
```tl
import gui.widgets.button;

let mut btn: button.Button;
button.create(&mut btn, 10, 10, 80, 30, "Click Me");

// In event loop:
if button.handle_event(&mut btn, &evt) {
    // Button was clicked!
}

// In draw:
button.draw(&mut btn, canvas_ptr);
```

### TextBox
```tl
import gui.widgets.textbox;

let mut tb: textbox.TextBox;
textbox.create(&mut tb, 10, 50, 200, 24);

// In event loop:
textbox.handle_event(&mut tb, &evt);

// Get text:
let text: *u8 = textbox.get_text(&tb);
```

### Label
```tl
import gui.widgets.label;

let mut lbl: label.Label;
label.create(&mut lbl, 10, 80, "Status: Ready", 0xFF000000);
label.draw(&lbl, canvas_ptr);
```

## Event Types

| Event            | Description              | Data            |
|------------------|--------------------------|-----------------|
| `EVT_KEY_DOWN`   | Key pressed              | scancode, ascii |
| `EVT_KEY_UP`     | Key released             | scancode, ascii |
| `EVT_MOUSE_DOWN` | Mouse button pressed     | x, y, button    |
| `EVT_MOUSE_UP`   | Mouse button released    | x, y, button    |
| `EVT_MOUSE_MOVE` | Mouse moved              | x, y            |
| `EVT_FOCUS`      | Window gained focus      | —               |
| `EVT_BLUR`       | Window lost focus        | —               |
| `EVT_CLOSE`      | Window close requested   | —               |
| `EVT_RESIZE`     | Window resized           | new_w, new_h    |
| `EVT_PAINT`      | Repaint needed           | —               |

## Color Format

Colors are 32-bit XRGB: `0xAARRGGBB`

```tl
const WHITE: u32 = 0xFFFFFFFF;
const BLACK: u32 = 0xFF000000;
const RED:   u32 = 0xFFFF0000;
const BLUE:  u32 = 0xFF0078D7;  // glowieStopper accent blue
```
