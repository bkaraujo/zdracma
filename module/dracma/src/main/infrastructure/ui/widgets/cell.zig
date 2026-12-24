//! A figure edited in its own cell, as in a spreadsheet. It takes the keyboard when it opens, with the figure marked: the
//! first digit typed replaces it, and from then on it types like the money field (digits enter on the right). Enter,
//! Tab and the arrows confirm and say where to go; Control+Enter confirms for the cells after it; Escape gives up; a
//! click anywhere else confirms where it is.
const std = @import("std");

const inputs = @import("infrastructure/ui/toolkit/input.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const moneys = @import("infrastructure/ui/widgets/money.zig");

/// What the person did with the cell: still typing, confirmed (staying, moving, or for the cells after it), or gave up.
pub const Move = enum { none, stay, up, down, left, right, following, cancel };

/// The cell being edited and what is typed in it; the screen keeps it.
pub const Editing = struct {
    row: usize,
    column: usize,
    cents: i64,
    /// Marked: the first digit typed replaces the figure.
    fresh: bool = true,
    /// Takes the keyboard on the next frame.
    claim: bool = true,
    /// Scrolls the grid to show it on the next frame.
    reveal: bool = true,
    move: Move = .none,

    /// Opens again where it is: after a refusal, the person fixes the figure.
    pub fn reopen(self: *Editing) void {
        self.move = .none;
        self.claim = true;
    }
};

pub fn editor(ui: *Ui, theme: *const themes.Theme, key: uis.Key, editing: *Editing) !void {
    const id = try ui.open(key, .{ .axis = .row, .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .cross = .center, .justify = .end });
    ui.holding.now = true;
    if (editing.claim) ui.focus = id;
    editing.claim = false;
    const state = try ui.interact(.{ .focusable = true });
    if (state.focused) try typed(ui, editing) else editing.move = .stay;
    try ui.paint(.{ .fill = .{ .color = theme.palette.surface, .radius = theme.radius } });

    const buttons = @import("infrastructure/ui/widgets/button.zig");
    try buttons.outline(ui, theme, true, theme.radius);
    ui.clip();
    var buffer: moneys.Buffer = undefined;
    const text = try ui.scratch.dupe(u8, moneys.format(&buffer, editing.cents));
    const style = themes.style(themes.regular, theme.sizes.body, ui.scale);
    const size = try ui.measure(text, style);
    const margin = ui.px(theme.space.small);
    _ = try ui.leaf(.{ .name = "text" }, .{ .content = .{ size[0] +| margin +| ui.px(2), size[1] } });
    if (editing.fresh) try ui.paint(.{ .bar = .{ .x = 0, .width = size[0], .color = theme.palette.selection } });
    const color = if (editing.cents < 0) theme.palette.negative else theme.palette.text;
    try ui.paint(.{ .text = .{ .text = text, .style = style, .color = color } });
    try ui.paint(.{ .bar = .{ .x = size[0] +| ui.px(1), .width = @max(ui.px(1), 1), .color = theme.palette.text } });
    try ui.close();
}

/// The first key that leaves the cell, then what is typed.
fn typed(ui: *Ui, editing: *Editing) !void {
    const input = &ui.input;
    var index: usize = 0;
    while (index < input.keys.items.len) {
        const move = moveOf(input.keys.items[index]);
        if (move == .none) {
            index += 1;
            continue;
        }
        _ = input.keys.orderedRemove(index);
        editing.move = move;
        break;
    }
    if (editing.fresh and (input.text.items.len > 0 or input.keys.items.len > 0)) {
        editing.fresh = false;
        if (input.text.items.len > 0) editing.cents = 0;
    }
    var result: moneys.Result = .{};
    try moneys.edit(ui, &editing.cents, .{}, &result);
}

/// Where a key sends the cell; none for the keys that type.
fn moveOf(press: inputs.KeyPress) Move {
    const keys = press.modifiers;
    if (keys.alt) return .none;
    return switch (press.key) {
        .enter => if (keys.control) .following else if (keys.shift) .up else .down,
        .tab => if (keys.shift) .left else .right,
        .up => .up,
        .down => .down,
        .left => .left,
        .right => .right,
        .escape => .cancel,
        else => .none,
    };
}
