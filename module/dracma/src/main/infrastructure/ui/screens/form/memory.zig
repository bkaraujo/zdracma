//! Memória de cálculo: what a value of a report is made of. Its figures, one per line down to the value itself, and
//! the transactions behind it. Shown in the side panel of detail (`panel`), the one style every screen uses to detail
//! a value at the right; a screen that shows only the transactions (Evolução) builds the panel with `begin`, `entries`
//! and `end`.
const std = @import("std");

const overview = @import("application/usecases/overview_use_case.zig");
const messages = @import("domain/shared/messages.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const lists = @import("infrastructure/ui/widgets/list.zig");
const tables = @import("infrastructure/ui/widgets/table.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// One figure of the memory; `strong` for the value it comes to.
pub const Line = struct { label: []const u8, value: []const u8, strong: bool = false };

/// What a memory shows.
pub const View = struct { title: []const u8, lines: []const Line, entries: []const overview.Entry };

/// The most the side panel is wide, in logical pixels, and its part of a narrow screen, in hundredths.
const width = 360;
const part = 37;

/// How wide the panel is where it and what is beside it have `room` physical pixels.
pub fn widthIn(ui: *const Ui, room: i32) i32 {
    return @min(ui.px(width), @divFloor(room * part, 100));
}

/// Opens the side panel of detail: a column at the right, its title and, when `closable`, a button to close it
/// (true when pressed). Its content goes before `end`.
pub fn begin(ui: *Ui, theme: *const themes.Theme, key: uis.Key, title: []const u8, closable: bool) !bool {
    const padding: uis.Insets = .symmetric(ui.px(theme.space.large), ui.px(14));
    const wide: uis.Size = .{ .upto = .{ .most = ui.px(width), .weight = part } };
    const box: uis.Box = .{ .width = wide, .height = .{ .grow = 1 }, .padding = padding, .gap = ui.px(theme.space.medium) };
    _ = try ui.open(key, box);
    const radius = theme.radius +| 2;
    try ui.paint(.{ .fill = .{ .color = theme.palette.surface, .radius = radius } });
    try ui.paint(.{ .border = .{ .color = theme.palette.border, .radius = radius } });
    _ = try ui.open(.{ .name = "head" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .center, .gap = ui.px(theme.space.medium) });
    try texts.label(ui, theme, .{ .name = "title" }, title, .{ .kind = .strong, .width = .{ .grow = 1 } });

    const buttons = @import("infrastructure/ui/widgets/button.zig");
    const label = messages.text("ui.common.close");
    const closed = closable and try buttons.button(ui, theme, .{ .name = "close" }, label, .{ .kind = .quiet, .dense = true });
    try ui.close();
    return closed;
}

pub fn end(ui: *Ui) !void {
    try ui.close();
}

/// The memory in the side panel: the figures, then the transactions under them.
// parameters: 5
pub fn panel(ui: *Ui, theme: *const themes.Theme, context: *const Context, view: View, scroll: *lists.Scroll) !bool {
    const closed = try begin(ui, theme, .{ .name = "detail" }, view.title, true);
    try lines(ui, theme, view.lines);
    try entries(ui, theme, context, view.entries, scroll);
    try end(ui);
    return closed;
}

/// The figures, a label at the left and its value at the right.
pub fn lines(ui: *Ui, theme: *const themes.Theme, found: []const Line) !void {
    for (found, 0..) |line, index| {
        _ = try ui.open(.{ .index = index }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.medium) });
        const kind: texts.Kind = if (line.strong) .strong else .body;
        try texts.label(ui, theme, .{ .name = "label" }, line.label, .{ .kind = if (line.strong) .strong else .muted, .width = .{ .grow = 1 } });
        try texts.label(ui, theme, .{ .name = "value" }, line.value, .{ .kind = kind, .alignment = .right });
        try ui.close();
    }
}

const columns = [_]tables.Column{
    .{ .title = messages.text("entry.ui.date"), .width = .{ .upto = .{ .most = 88, .weight = 88 } } },
    .{ .title = messages.text("entry.ui.description"), .width = .{ .grow = 44 } },
    .{ .title = messages.text("entry.ui.value"), .width = .{ .upto = .{ .most = 104, .weight = 78 } }, .alignment = .right },
};

/// The transactions, the latest first, on the day each counts; "Nenhum lançamento" when there is none.
// parameters: 5
pub fn entries(ui: *Ui, theme: *const themes.Theme, context: *const Context, found: []const overview.Entry, scroll: *lists.Scroll) !void {
    const none = messages.text("entry.ui.memory.none");
    if (found.len == 0) return texts.label(ui, theme, .{ .name = "none" }, none, .{ .kind = .muted, .width = .{ .grow = 1 } });
    const key: uis.Key = .{ .name = "entries" };
    const range = try tables.begin(ui, theme, key, &columns, scroll, found.len);
    for (found[range.first..range.end], range.first..) |entry, index| {
        _ = try tables.row(ui, theme, index, false);
        try tables.cell(ui, theme, &columns, 0, try contexts.day(context.scratch, entry.day));
        try tables.cell(ui, theme, &columns, 1, entry.description);
        try tables.cell(ui, theme, &columns, 2, try context.amount(entry.value));
        try tables.endRow(ui);
    }
    try tables.end(ui);
}
