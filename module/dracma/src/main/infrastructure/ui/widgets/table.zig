//! A table: a header, then rows in a scrolling list (only those in sight are described). Per row: `row`, a `cell`
//! per column, `endRow`. A row is chosen by a click; the app keeps which one. `beginBar` (closed by `endBar`) gives
//! the rows a scroll bar always in sight.
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const lists = @import("infrastructure/ui/widgets/list.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");


pub const Column = struct {
    title: []const u8,
    width: uis.Size = .{ .grow = 1 },
    alignment: uis.TextAlign = .left,
};

// parameters: 6
pub fn begin(ui: *Ui, theme: *const themes.Theme, key: uis.Key, columns: []const Column, scroll: *lists.Scroll, count: usize) !lists.Range {
    return open(ui, theme, key, columns, scroll, count, false);
}

/// The table with a scroll bar always in sight at the right of its rows.
// parameters: 6
pub fn beginBar(ui: *Ui, theme: *const themes.Theme, key: uis.Key, columns: []const Column, scroll: *lists.Scroll, count: usize) !lists.Range {
    return open(ui, theme, key, columns, scroll, count, true);
}

// parameters: 7
fn open(ui: *Ui, theme: *const themes.Theme, key: uis.Key, columns: []const Column, scroll: *lists.Scroll, count: usize, bar: bool) !lists.Range {
    _ = try ui.open(key, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 } });
    try ui.paint(.{ .border = .{ .color = theme.palette.border, .radius = theme.radius } });
    ui.clip();
    const height: uis.Size = .{ .fixed = ui.px(theme.row) };
    var inset = padding(ui, theme);
    if (bar) inset.right += ui.px(lists.bar_width);
    const header: uis.Box = .{ .axis = .row, .width = .{ .grow = 1 }, .height = height, .padding = inset, .cross = .center };
    _ = try ui.open(.{ .name = "header" }, header);
    try ui.paint(.{ .fill = .{ .color = theme.palette.stripe } });
    for (columns, 0..) |column, index| {
        const options: texts.Options = .{ .kind = .caption, .width = column.width, .alignment = column.alignment };
        try texts.label(ui, theme, .{ .index = index }, column.title, options);
    }
    try ui.close();
    return lists.begin(ui, theme, .{ .name = "rows" }, scroll, .{ .count = count, .height = ui.px(theme.row) }, .{ .bar = bar });
}

fn padding(ui: *const Ui, theme: *const themes.Theme) uis.Insets {
    return .symmetric(ui.px(theme.space.medium), 0);
}

/// Opens row `index`; `chosen` paints it as chosen. What the user does to it.
pub fn row(ui: *Ui, theme: *const themes.Theme, index: usize, chosen: bool) !uis.Interaction {
    const height: uis.Size = .{ .fixed = ui.px(theme.row) };
    const box: uis.Box = .{ .axis = .row, .width = .{ .grow = 1 }, .height = height, .padding = padding(ui, theme), .cross = .center };
    _ = try ui.open(.{ .index = index }, box);
    const state = try ui.interact(.{});
    const p = theme.palette;
    const fill = if (chosen) p.selection else if (state.hovered) p.hover else if (index % 2 == 1) p.stripe else p.surface;
    try ui.paint(.{ .fill = .{ .color = fill } });
    return state;
}

pub fn cell(ui: *Ui, theme: *const themes.Theme, columns: []const Column, index: usize, text: []const u8) !void {
    const column = columns[index];
    try texts.label(ui, theme, .{ .index = index }, text, .{ .width = column.width, .alignment = column.alignment });
}

/// A cell in a color of its own (amounts in and out).
// parameters: 6
pub fn coloredCell(ui: *Ui, theme: *const themes.Theme, columns: []const Column, index: usize, text: []const u8, color: uis.Color) !void {
    const column = columns[index];
    try texts.label(ui, theme, .{ .index = index }, text, .{ .width = column.width, .alignment = column.alignment, .color = color });
}

pub fn endRow(ui: *Ui) !void {
    try ui.close();
}

pub fn end(ui: *Ui) !void {
    try lists.end(ui);
    try ui.close();
}

pub fn endBar(ui: *Ui) !void {
    try lists.endBar(ui);
    try ui.close();
}
