//! Memória de cálculo: what a value of a report is made of. Its figures, one per line down to the value itself, and
//! the transactions behind it. Shown in the side panel of detail (`panel`), the one style every screen uses to detail
//! a value at the right; a screen that shows only the transactions (Evolução) builds the panel with `begin`, `entries`
//! and `end`. A click on a transaction opens its drawer, the same as the statement's.
const std = @import("std");

const overview = @import("application/usecases/overview_use_case.zig");
const messages = @import("domain/shared.zig").messages;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const removals = @import("infrastructure/ui/screens/dialog/entry_removal.zig");
const drawers = @import("infrastructure/ui/screens/dialog/statement_drawer.zig");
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

/// What the panel of detail keeps: how far its list is scrolled, and the drawer of the transaction clicked in it.
pub const Listed = struct {
    scroll: lists.Scroll = .{},
    drawer: drawers.Drawer,
    removal: removals.Removal = .{},

    pub fn init(gpa: std.mem.Allocator) Listed {
        return .{ .drawer = .init(gpa) };
    }

    pub fn deinit(self: *Listed) void {
        self.drawer.deinit();
    }

    /// When the drawer wants its next frame while it moves.
    pub fn wake(self: *const Listed, now: i64) ?i64 {
        return self.drawer.wake(now);
    }

    /// The drawer, over the shell, and the question of Excluir.
    pub fn overlays(self: *Listed, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        try self.drawer.build(ui, theme, context, &self.removal);
        if (try self.removal.build(ui, theme, context)) {
            self.drawer.close();
            context.book.say(messages.text("entry.ui.removed"));
        }
    }
};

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
pub fn panel(ui: *Ui, theme: *const themes.Theme, context: *const Context, view: View, listed: *Listed) !bool {
    const closed = try begin(ui, theme, .{ .name = "detail" }, view.title, true);
    try lines(ui, theme, view.lines);
    try entries(ui, theme, context, view.entries, listed);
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

/// The columns of the transactions; narrow, as they go in the side panel.
const columns = [_]tables.Column{
    .{ .title = messages.text("entry.ui.date"), .width = .{ .upto = .{ .most = 88, .weight = 88 } } },
    .{ .title = messages.text("entry.ui.description"), .width = .{ .grow = 44 } },
    .{ .title = messages.text("entry.ui.value"), .width = .{ .upto = .{ .most = 104, .weight = 78 } }, .alignment = .right },
};

/// The transactions, the latest first, on the day each counts; "Nenhum lançamento" when there is none. A click on one
/// opens its drawer.
// parameters: 5
pub fn entries(ui: *Ui, theme: *const themes.Theme, context: *const Context, found: []const overview.Entry, listed: *Listed) !void {
    const none = messages.text("entry.ui.memory.none");
    if (found.len == 0) return texts.label(ui, theme, .{ .name = "none" }, none, .{ .kind = .muted, .width = .{ .grow = 1 } });
    const key: uis.Key = .{ .name = "entries" };
    const range = try tables.begin(ui, theme, key, &columns, &listed.scroll, found.len);

    const ids = @import("domain/shared.zig").id;
    for (found[range.first..range.end], range.first..) |entry, index| {
        const open = if (listed.drawer.shown) |id| ids.eql(id, entry.transaction) else false;
        const state = try tables.row(ui, theme, index, open);
        try tables.cell(ui, theme, &columns, 0, try contexts.day(context.scratch, entry.day));
        try tables.cell(ui, theme, &columns, 1, entry.description);
        try tables.cell(ui, theme, &columns, 2, try context.amount(entry.value));
        try tables.endRow(ui);
        if (state.clicked) listed.drawer.open(context, entry.transaction);
    }
    try tables.end(ui);
}
