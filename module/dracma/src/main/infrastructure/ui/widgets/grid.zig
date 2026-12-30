//! A grid of figures: a column of names that stays, then columns of one width (the months) that share the room
//! left (never narrower than `cell_width`) and, when they don't fit, scroll sideways under their titles. The wheel
//! scrolls it both ways (sideways by the wheel's side move); a bar under it, when the columns don't fit, shows where
//! it is and takes a click or a drag. A click on a cell says which; a cell being edited holds an editor (`cell.zig`), and
//! the grid scrolls to show it when it opens or moves.
const std = @import("std");

const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const cells = @import("infrastructure/ui/widgets/cell.zig");
pub const Folding = @import("infrastructure/ui/widgets/folding.zig").Folding;
const texts = @import("infrastructure/ui/widgets/text.zig");

/// `tint` fills the cell (a figure out of the usual).
pub const Cell = struct { text: []const u8, color: ?uis.Color = null, tint: ?uis.Color = null };

/// What a row of a tree is: a group, open or closed, or a row with nothing under it. `flat` rows are of no tree and keep
/// no room for the button.
pub const Branch = enum { flat, leaf, open, closed };

/// A row of the grid: its name, in the column that stays, and its figures.
pub const Row = struct {
    name: []const u8,
    branch: Branch = .flat,
    /// Steps of indent.
    depth: u8 = 0,
    strong: bool = false,
    cells: []const Cell,
};

/// The widths in logical pixels; a column of figures takes at least `cell_width`.
/// `edit` is the cell being edited, if any.
pub const Spec = struct {
    head: []const u8,
    titles: []const []const u8,
    name_width: i32 = 220,
    cell_width: i32 = 104,
    edit: ?*cells.Editing = null,
    /// Told the row of the group whose name or button was clicked.
    toggled: *?usize,
};

/// How far it is scrolled, physical pixels; the app keeps it.
pub const Scroll = struct { top: i32 = 0, left: i32 = 0 };

/// The cell clicked.
pub const Pick = struct { row: usize, column: usize };

// parameters: 6
pub fn grid(ui: *Ui, theme: *const themes.Theme, key: uis.Key, scroll: *Scroll, spec: Spec, rows: []const Row) !?Pick {
    // Beside a panel of detail, it takes what the panel (`memory.zig`) leaves.
    const id = try ui.open(key, .{ .width = .{ .grow = 63 }, .height = .{ .grow = 1 } });
    try ui.paint(.{ .border = .{ .color = theme.palette.border, .radius = theme.radius } });
    ui.clip();
    const seen = seenOf(ui, id);
    const wide: i32 = @intCast(spec.titles.len);
    const high: i32 = @intCast(rows.len);
    const content: [2]i32 = .{ wide * ui.px(spec.cell_width), high * ui.px(theme.row) };
    // Without a size (its first frame) how far it scrolls can't be told: where it is stays for the next one.
    const sized = seen[0] > 0;
    if (sized) move(ui, theme, id, .{ .scroll = scroll, .spec = spec, .content = content, .seen = seen }) else ui.unmeasured = true;
    const at: Scroll = if (sized) scroll.* else .{};
    try header(ui, theme, at.left, spec);
    const picked = try body(ui, theme, at, spec, visibleOf(ui, theme, at.top, seen[1], rows));
    if (sized and content[0] > seen[0]) try track(ui, theme, scroll, content[0], seen[0]);
    try ui.close();
    return picked;
}

/// Where the grid is scrolled, what it shows, and the sizes of its content and of the part in sight.
const Moving = struct { scroll: *Scroll, spec: Spec, content: [2]i32, seen: [2]i32 };

/// Scrolls to the cell being edited, then by the wheel, no further than the content.
fn move(ui: *Ui, theme: *const themes.Theme, id: uis.Id, it: Moving) void {
    if (it.spec.edit) |editing| reveal(ui, theme, it.scroll, it.spec, editing, it.seen);
    const wheel = ui.takeScroll(id);
    it.scroll.left = std.math.clamp(it.scroll.left +| wheel[0], 0, @max(it.content[0] - it.seen[0], 0));
    it.scroll.top = std.math.clamp(it.scroll.top +| wheel[1], 0, @max(it.content[1] - it.seen[1], 0));
}

/// The cell being edited in sight, once when it opens or moves (when the columns scroll, each is `cell_width` wide).
// parameters: 6
fn reveal(ui: *const Ui, theme: *const themes.Theme, scroll: *Scroll, spec: Spec, editing: *cells.Editing, seen: [2]i32) void {
    if (!editing.reveal) return;
    editing.reveal = false;
    const width = ui.px(spec.cell_width);
    const height = ui.px(theme.row);
    const x = @as(i32, @intCast(editing.column)) * width;
    const y = @as(i32, @intCast(editing.row)) * height;
    scroll.left = @max(@min(scroll.left, x), x + width - seen[0]);
    scroll.top = @max(@min(scroll.top, y), y + height - seen[1]);
}

/// The size of the part that scrolls, in the frame before.
fn seenOf(ui: *const Ui, id: uis.Id) [2]i32 {
    const rect = ui.rectOf(id.child("body").child("values")) orelse return .{ 0, 0 };
    return .{ rect.w, rect.h };
}

/// The rows in sight, from the one at the top, and `first`, the place of the top one among all.
const Visible = struct { rows: []const Row, first: usize };

/// The rows `top` pixels down that fit in `seen`, one more for the part cut at the bottom; all of them before the
/// grid has a size (its first frame). The rows out of sight are not built: a frame of a long grid built them all.
fn visibleOf(ui: *const Ui, theme: *const themes.Theme, top: i32, seen: i32, rows: []const Row) Visible {
    if (seen <= 0) return .{ .rows = rows, .first = 0 };
    const height = ui.px(theme.row);
    const first = @min(@as(usize, @intCast(@divFloor(top, height))), rows.len);
    const end = @min(@as(usize, @intCast(@divFloor(top + seen, height) + 1)), rows.len);
    return .{ .rows = rows[first..end], .first = first };
}

fn header(ui: *Ui, theme: *const themes.Theme, left: i32, spec: Spec) !void {
    const height: uis.Size = .{ .fixed = ui.px(theme.row) };
    _ = try ui.open(.{ .name = "head" }, .{ .axis = .row, .width = .{ .grow = 1 }, .height = height, .cross = .center });
    try ui.paint(.{ .fill = .{ .color = theme.palette.stripe } });
    _ = try ui.open(.{ .name = "name" }, .{ .width = .{ .fixed = ui.px(spec.name_width) }, .padding = .symmetric(ui.px(theme.space.medium), 0) });
    try texts.label(ui, theme, .{ .name = "title" }, spec.head, .{ .kind = .caption, .width = .{ .grow = 1 } });
    try ui.close();
    _ = try ui.open(.{ .name = "titles" }, .{ .axis = .row, .width = .{ .grow = 1 } });
    ui.clip();
    ui.shape().scroll = .{ left, 0 };
    for (spec.titles, 0..) |title, index| {
        _ = try ui.open(.{ .index = index }, columnBox(ui, theme, spec, .fit));
        try texts.label(ui, theme, .{ .name = "title" }, title, .{ .kind = .caption, .width = .{ .grow = 1 }, .alignment = .right });
        try ui.close();
    }
    try ui.close();
    try ui.close();
}

// parameters: 5
fn body(ui: *Ui, theme: *const themes.Theme, scroll: Scroll, spec: Spec, visible: Visible) !?Pick {
    // The rows above the first in sight, as room, so the ones in sight stay where they would be.
    const above: uis.Size = .{ .fixed = @as(i32, @intCast(visible.first)) * ui.px(theme.row) };
    _ = try ui.open(.{ .name = "body" }, .{ .axis = .row, .width = .{ .grow = 1 }, .height = .{ .grow = 1 } });
    _ = try ui.open(.{ .name = "names" }, .{ .width = .{ .fixed = ui.px(spec.name_width) }, .height = .{ .grow = 1 } });
    ui.clip();
    ui.shape().scroll = .{ 0, scroll.top };
    _ = try ui.leaf(.{ .name = "above" }, .{ .width = .{ .grow = 1 }, .height = above });
    for (visible.rows, visible.first..) |row, index| {
        if (!try name(ui, theme, row, index)) continue;
        spec.toggled.* = index;
    }
    try ui.close();
    _ = try ui.open(.{ .name = "values" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 } });
    ui.clip();
    ui.shape().scroll = .{ scroll.left, scroll.top };
    _ = try ui.leaf(.{ .name = "above" }, .{ .width = .{ .grow = 1 }, .height = above });
    var picked: ?Pick = null;
    for (visible.rows, visible.first..) |row, index| {
        if (try line(ui, theme, spec, row, index)) |column| picked = .{ .row = index, .column = column };
    }
    try ui.close();
    try ui.close();
    return picked;
}

fn fillOf(theme: *const themes.Theme, index: usize) uis.Color {
    return if (index % 2 == 1) theme.palette.stripe else theme.palette.surface;
}

/// The name of a row; whether its group was clicked.
fn name(ui: *Ui, theme: *const themes.Theme, row: Row, index: usize) !bool {
    const indent = ui.px(theme.space.medium + 16 * @as(i32, row.depth));
    const padding: uis.Insets = .{ .left = indent, .top = 0, .right = ui.px(theme.space.medium), .bottom = 0 };
    const height: uis.Size = .{ .fixed = ui.px(theme.row) };
    const gap = ui.px(theme.space.medium);
    const box: uis.Box = .{ .axis = .row, .width = .{ .grow = 1 }, .height = height, .padding = padding, .cross = .center, .gap = gap };
    _ = try ui.open(.{ .index = index }, box);
    try ui.paint(.{ .fill = .{ .color = fillOf(theme, index) } });
    const clicked = try branch(ui, theme, row.branch);
    try texts.label(ui, theme, .{ .name = "name" }, row.name, .{ .kind = if (row.strong) .strong else .body, .width = .{ .grow = 1 } });
    try ui.close();
    return clicked;
}

/// The "+" or "−" of a group, or its room; whether the button or the rest of the name was clicked.
fn branch(ui: *Ui, theme: *const themes.Theme, kind: Branch) !bool {
    if (kind == .flat) return false;
    const trees = @import("infrastructure/ui/widgets/tree.zig");
    const square: uis.Size = .{ .fixed = ui.px(trees.toggle_side) };
    if (kind == .leaf) {
        _ = try ui.leaf(.{ .name = "toggle" }, .{ .width = square });
        return false;
    }
    const row = (try ui.interact(.{})).clicked;
    const buttons = @import("infrastructure/ui/widgets/button.zig");
    const sign = if (kind == .closed) "+" else "−";
    const button = try buttons.button(ui, theme, .{ .name = "toggle" }, sign, .{ .kind = .quiet, .width = square });
    return row or button;
}

/// The cells of a row; the one clicked.
// parameters: 5
fn line(ui: *Ui, theme: *const themes.Theme, spec: Spec, row: Row, index: usize) !?usize {
    const least: [2]i32 = .{ ui.px(spec.cell_width) * @as(i32, @intCast(row.cells.len)), 0 };
    _ = try ui.open(.{ .index = index }, .{ .axis = .row, .width = .{ .grow = 1 }, .min = least, .height = .{ .fixed = ui.px(theme.row) } });
    try ui.paint(.{ .fill = .{ .color = fillOf(theme, index) } });
    var clicked: ?usize = null;
    for (row.cells, 0..) |cell, column| {
        _ = try ui.open(.{ .index = column }, columnBox(ui, theme, spec, .{ .grow = 1 }));
        if (cell.tint) |tint| try ui.paint(.{ .fill = .{ .color = tint } });
        if ((try ui.interact(.{})).clicked) clicked = column;
        if (editingAt(spec, index, column)) |editing| {
            try cells.editor(ui, theme, .{ .name = "editor" }, editing);
        } else try figure(ui, theme, row.strong, cell);
        try ui.close();
    }
    try ui.close();
    return clicked;
}

fn figure(ui: *Ui, theme: *const themes.Theme, strong: bool, cell: Cell) !void {
    const kind: texts.Kind = if (strong) .strong else .body;
    const options: texts.Options = .{ .kind = kind, .width = .{ .grow = 1 }, .alignment = .right, .color = cell.color };
    try texts.label(ui, theme, .{ .name = "text" }, cell.text, options);
}

fn editingAt(spec: Spec, row: usize, column: usize) ?*cells.Editing {
    const editing = spec.edit orelse return null;
    return if (editing.row == row and editing.column == column) editing else null;
}

/// A column of figures: its share of the room, at least `cell_width`.
fn columnBox(ui: *const Ui, theme: *const themes.Theme, spec: Spec, height: uis.Size) uis.Box {
    const padding: uis.Insets = .symmetric(ui.px(theme.space.medium), 0);
    const min: [2]i32 = .{ ui.px(spec.cell_width), 0 };
    return .{ .axis = .row, .width = .{ .grow = 1 }, .min = min, .height = height, .padding = padding, .cross = .center };
}

/// Where the columns are, as a bar; a click or a drag on it moves them.
// parameters: 5
fn track(ui: *Ui, theme: *const themes.Theme, scroll: *Scroll, content: i32, seen: i32) !void {
    const height = @max(ui.px(8), 1);
    const id = try ui.leaf(.{ .name = "track" }, .{ .width = .{ .grow = 1 }, .height = .{ .fixed = height } });
    if ((try ui.interact(.{})).held) drag(ui, id, scroll, content, seen);
    const radius: u16 = @intCast(@divFloor(height, 2));
    try ui.paint(.{ .fill = .{ .color = theme.palette.stripe } });
    const whole: f32 = @floatFromInt(content);
    const left = @as(f32, @floatFromInt(scroll.left)) / whole;
    const span: uis.Span = .{ .left = left, .top = 0, .right = @as(f32, @floatFromInt(scroll.left + seen)) / whole, .bottom = 1 };
    try ui.paint(.{ .patch = .{ .span = span, .color = theme.palette.pressed, .radius = radius } });
}

// parameters: 5
// coverage: off
/// The columns centered where the pointer holds the bar (a held bar was there, and so was the pointer).
fn drag(ui: *const Ui, id: uis.Id, scroll: *Scroll, content: i32, seen: i32) void {
    const rect = ui.rectOf(id) orelse return;
    const pointer = ui.input.pointer orelse return;
    const middle = @divFloor(@as(i64, pointer[0] - rect.x) * content, @max(rect.w, 1)) - @divFloor(seen, 2);
    scroll.left = @intCast(std.math.clamp(middle, 0, content - seen));
}
