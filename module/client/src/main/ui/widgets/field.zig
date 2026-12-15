//! A one-line text field over an `Editor`: click or drag to place the caret and select, arrows, Home/End (Shift
//! extends), Backspace/Delete, Control+A/C/X/V with the system's clipboard, Enter submits. The text scrolls sideways to
//! keep the caret in sight.
const std = @import("std");
const uis = @import("ui/ui.zig");
const themes = @import("ui/theme.zig");
const inputs = @import("ui/input.zig");
const editors = @import("ui/widgets/editor.zig");
const buttons = @import("ui/widgets/button.zig");
const Ui = uis.Ui;
const Editor = editors.Editor;

pub const Options = struct {
    placeholder: []const u8 = "",
    width: uis.Size = .{ .grow = 1 },
    /// `.end` keeps the text right (amounts).
    justify: uis.Justify = .start,
};

pub const Result = struct { changed: bool = false, submitted: bool = false, focused: bool = false };

pub fn field(ui: *Ui, theme: *const themes.Theme, key: uis.Key, editor: *Editor, options: Options) !Result {
    const padding = ui.px(theme.space.medium);
    const height: uis.Size = .{ .fixed = ui.px(theme.row) };
    const inset: uis.Insets = .symmetric(padding, 0);
    const box: uis.Box = .{ .axis = .row, .width = options.width, .height = height, .padding = inset, .cross = .center, .justify = options.justify };
    const id = try ui.open(key, box);
    const state = try ui.interact(.{ .focusable = true });
    var result: Result = .{ .focused = state.focused };
    if (state.focused) try edit(ui, editor, &result);
    const style = themes.style(themes.regular, theme.sizes.body, ui.scale);
    if (ui.rectOf(id.child("text"))) |rect| try point(ui, editor, style, state, rect.x);
    if (ui.rectOf(id)) |rect| try follow(ui, editor, style, rect.w - 2 * padding);
    ui.shape().scroll = .{ editor.offset, 0 };
    try ui.paint(.{ .fill = .{ .color = theme.palette.surface, .radius = theme.radius } });
    try buttons.outline(ui, theme, state.focused, theme.radius);
    ui.clip();
    try content(ui, theme, editor, style, .{ .focused = state.focused, .options = options });
    try ui.close();
    return result;
}

/// The text, its selection and its caret (or the placeholder).
const How = struct { focused: bool, options: Options };

fn content(ui: *Ui, theme: *const themes.Theme, editor: *const Editor, style: uis.Style, how: How) !void {
    const text = editor.slice();
    const shown = if (text.len == 0) how.options.placeholder else text;
    const size = try ui.measure(shown, style);
    _ = try ui.leaf(.{ .name = "text" }, .{ .content = .{ size[0] +| ui.px(1), size[1] } });
    if (how.focused and editor.cursor != editor.anchor) {
        const range = editor.selection();
        const from = try width(ui, text[0..range[0]], style);
        const to = try width(ui, text[0..range[1]], style);
        try ui.paint(.{ .bar = .{ .x = from, .width = to - from, .color = theme.palette.selection } });
    }
    const color = if (text.len == 0) theme.palette.muted else theme.palette.text;
    try ui.paint(.{ .text = .{ .text = shown, .style = style, .color = color } });
    if (!how.focused) return;
    const caret = try width(ui, text[0..editor.cursor], style);
    try ui.paint(.{ .bar = .{ .x = caret, .width = @max(ui.px(1), 1), .color = theme.palette.text } });
}

fn width(ui: *Ui, text: []const u8, style: uis.Style) !i32 {
    return (try ui.measure(text, style))[0];
}

/// The keys, typed text and pasted text, while the field has the keyboard.
fn edit(ui: *Ui, editor: *Editor, result: *Result) !void {
    const input = &ui.input;
    var index: usize = 0;
    while (index < input.keys.items.len) {
        if (try apply(ui, editor, input.keys.items[index], result)) _ = input.keys.orderedRemove(index) else index += 1;
    }
    if (input.text.items.len > 0) result.changed = try editor.insert(input.text.items) or result.changed;
    input.text.clearRetainingCapacity();
    if (input.pasted) result.changed = try editor.insert(firstLine(input.paste.items)) or result.changed;
    input.pasted = false;
}

/// What a key does; false when the field leaves it to others (Tab, Escape).
fn apply(ui: *Ui, editor: *Editor, press: inputs.KeyPress, result: *Result) !bool {
    const extend = press.modifiers.shift;
    switch (press.key) {
        .left => editor.left(extend),
        .right => editor.right(extend),
        .home => editor.moveTo(0, extend),
        .end => editor.moveTo(editor.slice().len, extend),
        .backspace => result.changed = editor.backspace() or result.changed,
        .delete => result.changed = editor.delete() or result.changed,
        .enter => result.submitted = true,
        .character => return shortcut(ui, editor, press, result),
        else => return false,
    }
    return true;
}

fn shortcut(ui: *Ui, editor: *Editor, press: inputs.KeyPress, result: *Result) !bool {
    if (!press.modifiers.control) return false;
    switch (press.codepoint) {
        'a' => editor.selectAll(),
        'c' => if (editor.selected().len > 0) try ui.copy(editor.selected()),
        'x' => if (editor.selected().len > 0) {
            try ui.copy(editor.selected());
            result.changed = editor.delete() or result.changed;
        },
        'v' => ui.paste(),
        else => return false,
    }
    return true;
}

/// A field holds one line: what is pasted stops at the first line break.
fn firstLine(text: []const u8) []const u8 {
    return text[0 .. std.mem.indexOfAny(u8, text, "\r\n") orelse text.len];
}

/// A press puts the caret under the pointer; dragging with the button held selects.
fn point(ui: *Ui, editor: *Editor, style: uis.Style, state: uis.Interaction, start: i32) !void {
    if (!state.held) return;
    const at = ui.input.pointer orelse return;
    const x = at[0] - start;
    editor.moveTo(try nearest(ui, editor.slice(), style, x), !state.pressed);
}

/// The character boundary nearest to `x` pixels from the text's start.
fn nearest(ui: *Ui, text: []const u8, style: uis.Style, x: i32) !usize {
    var best: usize = 0;
    var distance: u64 = @abs(@as(i64, x));
    var index: usize = 0;
    while (index < text.len) {
        index = editors.following(text, index);
        const gap: u64 = @abs(@as(i64, try width(ui, text[0..index], style)) - x);
        if (gap < distance) {
            best = index;
            distance = gap;
        }
    }
    return best;
}

/// Scrolls so the caret stays inside the `visible` pixels.
fn follow(ui: *Ui, editor: *Editor, style: uis.Style, visible: i32) !void {
    const caret = try width(ui, editor.slice()[0..editor.cursor], style);
    const total = try width(ui, editor.slice(), style);
    const room = @max(visible - ui.px(1), 0);
    if (caret - editor.offset > room) editor.offset = caret - room;
    if (caret < editor.offset) editor.offset = caret;
    editor.offset = std.math.clamp(editor.offset, 0, @max(total - room, 0));
}
