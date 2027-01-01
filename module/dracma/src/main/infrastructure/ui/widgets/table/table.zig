//! The functions of `widgets/table`; the types name the ones that are their methods.
const themes = @import("infrastructure/ui/toolkit.zig").theme;
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const Ui = uis.Ui;
const lists = @import("infrastructure/ui/widgets/list.zig");
const types = @import("infrastructure/ui/widgets/table/types.zig");
const Column = types.Column;
const texts = @import("infrastructure/ui/widgets/text.zig");

/// The width in physical pixels, for the header, the cells and what a screen puts in the place of one.
pub fn size(self: Column, ui: *const Ui) uis.Size {
    return switch (self.width) {
        .fixed => |logical| .{ .fixed = ui.px(logical) },
        .upto => |wide| .{ .upto = .{ .most = ui.px(wide.most), .weight = wide.weight } },
        else => self.width,
    };
}

// parameters: 6
pub fn begin(ui: *Ui, theme: *const themes.Theme, key: uis.Key, columns: []const Column, scroll: *lists.Scroll, count: usize) !lists.Range {
    return tall(ui, theme, key, columns, scroll, .{ .count = count, .height = ui.px(theme.row) });
}

/// As `begin`, with rows `rows.height` high.
// parameters: 6
pub fn tall(ui: *Ui, theme: *const themes.Theme, key: uis.Key, columns: []const Column, scroll: *lists.Scroll, rows: lists.Rows) !lists.Range {
    _ = try ui.open(key, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 } });
    try ui.paint(.{ .border = .{ .color = theme.palette.border, .radius = theme.radius } });
    ui.clip();
    const height: uis.Size = .{ .fixed = ui.px(theme.row) };
    var inset = padding(ui, theme);
    inset.right += ui.px(lists.bar_width);
    const header: uis.Box = .{ .axis = .row, .width = .{ .grow = 1 }, .height = height, .padding = inset, .cross = .center };
    _ = try ui.open(.{ .name = "header" }, header);
    try ui.paint(.{ .fill = .{ .color = theme.palette.stripe } });
    for (columns, 0..) |column, index| {
        const options: texts.Options = .{ .kind = .caption, .width = column.size(ui), .alignment = column.alignment };
        try texts.label(ui, theme, .{ .index = index }, column.title, options);
    }
    try ui.close();
    return lists.begin(ui, theme, .{ .name = "rows" }, scroll, rows, .{ .bar = true });
}

fn padding(ui: *const Ui, theme: *const themes.Theme) uis.Insets {
    return .symmetric(ui.px(theme.space.medium), 0);
}

/// Opens row `index`; `chosen` paints it as chosen. What the user does to it.
pub fn row(ui: *Ui, theme: *const themes.Theme, index: usize, chosen: bool) !uis.Interaction {
    return rowOf(ui, theme, index, chosen, ui.px(theme.row));
}

/// As `row`, `height` physical pixels high (a table begun with `tall`).
// parameters: 5
pub fn rowOf(ui: *Ui, theme: *const themes.Theme, index: usize, chosen: bool, height: i32) !uis.Interaction {
    const box: uis.Box = .{ .axis = .row, .width = .{ .grow = 1 }, .height = .{ .fixed = height }, .padding = padding(ui, theme), .cross = .center };
    _ = try ui.open(.{ .index = index }, box);
    const state = try ui.interact(.{});
    const p = theme.palette;
    const fill = if (chosen) p.selection else if (state.hovered) p.hover else if (index % 2 == 1) p.stripe else p.surface;
    try ui.paint(.{ .fill = .{ .color = fill } });
    return state;
}

pub fn cell(ui: *Ui, theme: *const themes.Theme, columns: []const Column, index: usize, text: []const u8) !void {
    const column = columns[index];
    try texts.label(ui, theme, .{ .index = index }, text, .{ .width = column.size(ui), .alignment = column.alignment });
}

/// A cell in a color of its own (amounts in and out).
// parameters: 6
pub fn coloredCell(ui: *Ui, theme: *const themes.Theme, columns: []const Column, index: usize, text: []const u8, color: uis.Color) !void {
    const column = columns[index];
    try texts.label(ui, theme, .{ .index = index }, text, .{ .width = column.size(ui), .alignment = column.alignment, .color = color });
}

pub fn endRow(ui: *Ui) !void {
    try ui.close();
}

pub fn end(ui: *Ui) !void {
    try lists.endBar(ui);
    try ui.close();
}
