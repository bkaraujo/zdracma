//! A one-line text field over an `Editor`: click or drag to place the caret and select, arrows, Home/End (Shift
//! extends), Backspace/Delete, all but Home/End by word with Control, Control+A/C/X/V with the system's clipboard, Enter
//! submits. The text scrolls sideways to keep the caret in sight.
const std = @import("std");

const inputs = @import("infrastructure/ui/toolkit/input.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const editors = @import("infrastructure/ui/widgets/editor.zig");
const Editor = editors.Editor;

/// How a field looks; the `placeholder` shows, muted, while there is no text.
pub const Options = struct {
    placeholder: []const u8 = "",
    width: uis.Size = .{ .grow = 1 },
    /// `.end` keeps the text right (amounts).
    justify: uis.Justify = .start,
    /// Stars in place of the text, which never goes to the clipboard (a password).
    secret: bool = false,
};

/// What a secret is drawn from, a slice of it: a longer secret shows only this many stars.
const stars: [256]u8 = @splat('*');

/// What the field shows of the text: a star for each character of a secret.
fn shownOf(editor: *const Editor, secret: bool) []const u8 {
    const text = editor.slice();
    return if (secret) stars[0..starsOf(text)] else text;
}

/// How many stars stand for `text`.
fn starsOf(text: []const u8) usize {
    var count: usize = 0;
    var index: usize = 0;
    while (index < text.len and count < stars.len) : (count += 1) index = editors.following(text, index);
    return count;
}

/// Where byte `at` of the text is in what is shown.
fn shownAt(editor: *const Editor, at: usize, secret: bool) usize {
    return if (secret) starsOf(editor.slice()[0..at]) else at;
}

/// The byte of the text where `at` of what is shown is.
fn textAt(editor: *const Editor, at: usize, secret: bool) usize {
    if (!secret) return at;
    var index: usize = 0;
    for (0..at) |_| index = editors.following(editor.slice(), index);
    return index;
}

/// What happened to the field on this frame: its text changed, Enter was pressed, and whether it has the keyboard.
pub const Result = struct { changed: bool = false, submitted: bool = false, focused: bool = false };

pub fn field(ui: *Ui, theme: *const themes.Theme, key: uis.Key, editor: *Editor, options: Options) !Result {
    const padding = ui.px(theme.space.medium);
    const height: uis.Size = .{ .fixed = ui.px(theme.row) };
    const inset: uis.Insets = .symmetric(padding, 0);
    const box: uis.Box = .{ .axis = .row, .width = options.width, .height = height, .padding = inset, .cross = .center, .justify = options.justify };
    const id = try ui.open(key, box);
    const state = try ui.interact(.{ .focusable = true, .lead = .field });
    var result: Result = .{ .focused = state.focused };
    if (state.focused) try edit(ui, editor, &result, options.secret);
    if (result.changed) ui.input.edited();
    const style = themes.style(themes.regular, theme.sizes.body, ui.scale);
    const look: Look = .{ .style = style, .secret = options.secret };
    if (ui.rectOf(id.child("text"))) |rect| try point(ui, editor, look, state, rect.x);
    if (ui.rectOf(id)) |rect| try follow(ui, editor, look, rect.w - 2 * padding);
    ui.shape().scroll = .{ editor.offset, 0 };
    try ui.paint(.{ .fill = .{ .color = theme.palette.surface, .radius = theme.radius } });

    const buttons = @import("infrastructure/ui/widgets/button.zig");
    try buttons.outline(ui, theme, state.focused, theme.radius);
    ui.clip();
    try content(ui, theme, editor, style, .{ .focused = state.focused, .options = options });
    try ui.close();
    return result;
}

/// The text, its selection and its caret (or the placeholder).
const How = struct { focused: bool, options: Options };

fn content(ui: *Ui, theme: *const themes.Theme, editor: *const Editor, style: uis.Style, how: How) !void {
    const text = shownOf(editor, how.options.secret);
    // The frame is laid out after the caller acts, and what it does may free the editor (a line taken out).
    const shown = if (text.len == 0) how.options.placeholder else try ui.scratch.dupe(u8, text);
    const size = try ui.measure(shown, style);
    _ = try ui.leaf(.{ .name = "text" }, .{ .content = .{ try width(ui, shown, style) +| ui.px(1), size[1] } });
    if (how.focused and editor.cursor != editor.anchor) {
        const range = editor.selection();
        const from = try width(ui, text[0..shownAt(editor, range[0], how.options.secret)], style);
        const to = try width(ui, text[0..shownAt(editor, range[1], how.options.secret)], style);
        try ui.paint(.{ .bar = .{ .x = from, .width = to - from, .color = theme.palette.selection } });
    }
    const color = if (text.len == 0) theme.palette.muted else theme.palette.text;
    try ui.paint(.{ .text = .{ .text = shown, .style = style, .color = color } });
    if (!how.focused) return;
    const caret = try width(ui, text[0..shownAt(editor, editor.cursor, how.options.secret)], style);
    try ui.paint(.{ .bar = .{ .x = caret, .width = @max(ui.px(1), 1), .color = theme.palette.text } });
}

/// Counts the spaces at the end, or the caret would stay still as they are typed.
fn width(ui: *Ui, text: []const u8, style: uis.Style) !i32 {
    return uis.penAfter(ui, text, style);
}

/// The keys, typed text and pasted text, while the field has the keyboard.
fn edit(ui: *Ui, editor: *Editor, result: *Result, secret: bool) !void {
    const input = &ui.input;
    var index: usize = 0;
    while (index < input.keys.items.len) {
        const keyed: Keyed = .{ .result = result, .secret = secret };
        if (try apply(ui, editor, input.keys.items[index], keyed)) _ = input.keys.orderedRemove(index) else index += 1;
    }
    if (input.text.items.len > 0) result.changed = try editor.insert(input.text.items) or result.changed;
    input.text.clearRetainingCapacity();
    if (input.takePaste(ui.focus)) |text| result.changed = try editor.insert(firstLine(text)) or result.changed;
}

/// Where a key's effect goes, and whether the text is a secret.
const Keyed = struct { result: *Result, secret: bool };

/// What a key does; false when the field leaves it to others (Tab, Escape).
fn apply(ui: *Ui, editor: *Editor, press: inputs.KeyPress, keyed: Keyed) !bool {
    const result = keyed.result;
    const extend = press.modifiers.shift;
    if (press.modifiers.control and byWord(editor, press, keyed)) return true;
    switch (press.key) {
        .left => editor.left(extend),
        .right => editor.right(extend),
        .home => editor.moveTo(0, extend),
        .end => editor.moveTo(editor.slice().len, extend),
        .backspace => result.changed = editor.backspace() or result.changed,
        .delete => result.changed = editor.delete() or result.changed,
        .enter => result.submitted = true,
        .character => return shortcut(ui, editor, press, keyed),
        else => return false,
    }
    return true;
}

/// The arrows, Backspace and Delete with Control; false for any other key. A secret is one word: where its words are is
/// not shown.
fn byWord(editor: *Editor, press: inputs.KeyPress, keyed: Keyed) bool {
    const text = editor.slice();
    const to = switch (press.key) {
        .left, .backspace => if (keyed.secret) 0 else editors.wordBefore(text, editor.cursor),
        .right, .delete => if (keyed.secret) text.len else editors.wordAfter(text, editor.cursor),
        else => return false,
    };
    if (press.key == .left or press.key == .right) {
        editor.moveTo(to, press.modifiers.shift);
    } else {
        keyed.result.changed = editor.deleteTo(to) or keyed.result.changed;
    }
    return true;
}

fn shortcut(ui: *Ui, editor: *Editor, press: inputs.KeyPress, keyed: Keyed) !bool {
    if (!press.modifiers.control) return false;
    switch (press.codepoint) {
        'a' => editor.selectAll(),
        'c' => try copy(ui, editor, keyed.secret),
        'x' => if (editor.selected().len > 0) {
            try copy(ui, editor, keyed.secret);
            keyed.result.changed = editor.delete() or keyed.result.changed;
        },
        'v' => ui.paste(),
        else => return false,
    }
    return true;
}

/// The selection to the clipboard, unless it is of a secret.
fn copy(ui: *Ui, editor: *const Editor, secret: bool) !void {
    if (secret or editor.selected().len == 0) return;
    try ui.copy(editor.selected());
}

/// A field holds one line: what is pasted stops at the first line break.
fn firstLine(text: []const u8) []const u8 {
    return text[0 .. std.mem.indexOfAny(u8, text, "\r\n") orelse text.len];
}

/// How the text is drawn: its style, and stars for a secret.
const Look = struct { style: uis.Style, secret: bool };

/// A press puts the caret under the pointer; dragging with the button held selects.
fn point(ui: *Ui, editor: *Editor, look: Look, state: uis.Interaction, start: i32) !void {
    if (!state.held) return;
    const at = ui.input.pointer orelse return;
    const x = at[0] - start;
    const shown = try nearest(ui, shownOf(editor, look.secret), look.style, x);
    editor.moveTo(textAt(editor, shown, look.secret), !state.pressed);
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
fn follow(ui: *Ui, editor: *Editor, look: Look, visible: i32) !void {
    const text = shownOf(editor, look.secret);
    const caret = try width(ui, text[0..shownAt(editor, editor.cursor, look.secret)], look.style);
    const total = try width(ui, text, look.style);
    const room = @max(visible - ui.px(1), 0);
    if (caret - editor.offset > room) editor.offset = caret - room;
    if (caret < editor.offset) editor.offset = caret;
    editor.offset = std.math.clamp(editor.offset, 0, @max(total - room, 0));
}
