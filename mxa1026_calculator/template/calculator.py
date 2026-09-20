#!/usr/bin/env python3
"""Terminal UI Calculator with curses-based interface.

Provides a console-based calculator with basic arithmetic operations:
- Addition (+)
- Subtraction (-)
- Multiplication (*)
- Division (/)

Features:
- Real-time expression input
- Error handling for invalid input
- Clear (C) to reset
- Backspace to delete
- Enter to evaluate
- Keyboard navigation support
"""

import curses
import sys


def main(stdscr):
    """Main function to run the terminal calculator."""
    # Curses setup
    curses.curs_set(0)  # Hide cursor
    curses.noecho()  # Don't echo input keys
    stdscr.keypad(True)  # Enable keypad mode

    # Color pairs
    curses.start_color()
    curses.init_pair(1, curses.COLOR_GREEN, curses.COLOR_BLACK)  # Normal text
    curses.init_pair(2, curses.COLOR_CYAN, curses.COLOR_BLACK)  # Operator
    curses.init_pair(3, curses.COLOR_YELLOW, curses.COLOR_BLACK)  # Error
    curses.init_pair(4, curses.COLOR_BLUE, curses.COLOR_BLACK)  # Input

    # Get screen dimensions
    sh, sw = stdscr.getmaxyx()

    # Calculator state
    expression = ""
    result = ""
    show_result = False
    cursor_pos = len(expression)

    # UI layout
    input_height = 3
    button_area_height = sh - input_height - 2

    def draw_ui():
        """Draw the calculator UI."""
        stdscr.clear()

        # Draw header
        stdscr.attron(curses.color_pair(1))
        stdscr.addstr(0, 2, " TERMINAL CALCULATOR ".center(sw - 4, "="))
        stdscr.attroff(curses.color_pair(1))

        # Draw expression/result line
        y = 1
        if show_result and result:
            stdscr.attron(curses.color_pair(3))
            stdscr.addstr(y, 2, f" = {result}")
            stdscr.attroff(curses.color_pair(3))
            y += 1

        # Show expression
        disp_expr = expression if not show_result else ""
        if not show_result and not expression:
            disp_expr = "0"

        # Truncate if too long
        if len(disp_expr) > sw - 4:
            disp_expr = "..." + disp_expr[-(sw - 6):]

        stdscr.attron(curses.color_pair(4))
        stdscr.addstr(y, 2, disp_expr.ljust(sw - 4))
        stdscr.attroff(curses.color_pair(4))

        # Draw buttons
        buttons = [
            ("C", 1, 0),  # Clear
            ("←", 1, 1),  # Backspace
            ("/", 1, 2),  # Division
            ("7", 2, 0),
            ("8", 2, 1),
            ("9", 2, 2),
            ("*", 2, 3),
            ("4", 3, 0),
            ("5", 3, 1),
            ("6", 3, 2),
            ("-", 3, 3),
            ("1", 4, 0),
            ("2", 4, 1),
            ("3", 4, 2),
            ("+", 4, 3),
            ("0", 5, 0, 2),  # Span 2 columns
            (".", 5, 2),
            ("=", 5, 3),
        ]

        # Calculate button dimensions
        n_cols = 4
        btn_w = (sw - 6) // n_cols - 1
        btn_h = 1

        for label, by, bx in buttons:
            # Handle colspan
            col_span = 1
            if label == "0":
                col_span = 2

            x = bx * (btn_w + 1) + 2
            y = by + input_height + 1

            # Check if button fits
            if x + col_span * btn_w > sw - 2:
                continue

            # Highlight selected button
            if show_result and label in ("C", "="):
                attr = curses.color_pair(2)
            else:
                attr = curses.color_pair(1)

            # Draw button border
            try:
                if x + col_span * btn_w <= sw - 2 and y + btn_h <= sh - 2:
                    stdscr.attron(attr)
                    if show_result and label == "C":
                        stdscr.addstr(y, x, f" {label} ".ljust(col_span * btn_w + 2, " ")[:col_span * btn_w + 2])
                    else:
                        stdscr.addstr(y, x, f" {label} ".ljust(col_span * btn_w + 2, " ")[:col_span * btn_w + 2])
                    stdscr.attroff(attr)
            except curses.error:
                pass

        stdscr.refresh()

    def evaluate_expression(expr):
        """Evaluate a mathematical expression safely."""
        try:
            # Only allow numbers and operators
            allowed = set("0123456789.+-*/() ")
            if not all(c in allowed for c in expr):
                return None, "Invalid characters"

            # Use Python's eval with restricted globals
            result = eval(expr, {"__builtins__": {}}, {})
            # Check for common errors
            if isinstance(result, complex):
                return None, "Complex result"
            if result != result:  # NaN check
                return None, "Invalid result"
            if abs(result) == float('inf'):
                return None, "Overflow"
            return str(result), None
        except ZeroDivisionError:
            return None, "Division by zero"
        except SyntaxError:
            return None, "Syntax error"
        except Exception as e:
            return None, str(e)

    def handle_key(key):
        """Handle a key press."""
        nonlocal expression, result, show_result, cursor_pos

        if key in ("\n", "\r", "\n\n"):  # Enter
            if expression:
                new_result, error = evaluate_expression(expression)
                if error:
                    show_result = True
                    result = error
                else:
                    show_result = True
                    result = new_result
                expression = ""
                cursor_pos = 0
            return

        if key == "C":  # Clear
            expression = ""
            result = ""
            show_result = False
            cursor_pos = 0
            return

        if key == "\b":  # Backspace
            if cursor_pos > 0 and cursor_pos <= len(expression):
                expression = expression[:cursor_pos - 1] + expression[cursor_pos:]
                cursor_pos -= 1
            return

        if key in ("q", "Q", "q"):  # Quit
            sys.exit(0)

        # Regular character input
        if len(key) == 1 and key.isprintable():
            if show_result:
                expression = ""
                show_result = False
            expression = expression[:cursor_pos] + key + expression[cursor_pos:]
            cursor_pos += 1

    # Main loop
    while True:
        draw_ui()
        key = stdscr.getkey()

        handle_key(key)


if __name__ == "__main__":
    try:
        curses.wrapper(main)
    except KeyboardInterrupt:
        sys.exit(0)