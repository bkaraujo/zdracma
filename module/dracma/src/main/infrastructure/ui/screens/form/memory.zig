// imports: 12
//! Memória de cálculo: what a value of a report is made of. Its figures, one per line down to the value itself, and
//! the transactions behind it. Shown in the side panel of detail (`panel`), the one style every screen uses to detail
//! a value at the right; a screen that shows only the transactions (Evolução) builds the panel with `begin`, `entries`
//! and `end`.
const std = @import("std");

const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const model = @import("domain/ledger/transaction.zig");
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const sums = @import("domain/reporting/sums.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const buttons = @import("infrastructure/ui/widgets/button.zig");
const lists = @import("infrastructure/ui/widgets/list.zig");
const tables = @import("infrastructure/ui/widgets/table.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");


/// One figure of the memory; `strong` for the value it comes to.
pub const Line = struct { label: []const u8, value: []const u8, strong: bool = false };

/// What a memory shows.
pub const View = struct { title: []const u8, lines: []const Line, entries: []const sums.Entry };

/// The realized transactions of `account` (and its subaccounts) in `months` months from `first`.
pub fn entriesOf(context: *const Context, account: ids.Id, first: date.YearMonth, months: u16) ![]const sums.Entry {
    const last = date.last(date.plus(first, @as(i32, months) - 1));
    const spec: sums.EntriesSpec = .{ .account = account, .range = .{ .first = date.first(first), .last = last } };
    return sums.entries(context.book.ledger(), context.scratch, spec);
}

/// The width of the side panel, logical pixels.
pub const width = 360;

/// Opens the side panel of detail: a column at the right, its title and, when `closable`, a button to close it
/// (true when pressed). Its content goes before `end`.
pub fn begin(ui: *Ui, theme: *const themes.Theme, key: uis.Key, title: []const u8, closable: bool) !bool {
    const padding: uis.Insets = .symmetric(ui.px(theme.space.large), ui.px(14));
    const box: uis.Box = .{ .width = .{ .fixed = ui.px(width) }, .height = .{ .grow = 1 }, .padding = padding, .gap = ui.px(theme.space.medium) };
    _ = try ui.open(key, box);
    const radius = theme.radius +| 2;
    try ui.paint(.{ .fill = .{ .color = theme.palette.surface, .radius = radius } });
    try ui.paint(.{ .border = .{ .color = theme.palette.border, .radius = radius } });
    _ = try ui.open(.{ .name = "head" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .center, .gap = ui.px(theme.space.medium) });
    try texts.label(ui, theme, .{ .name = "title" }, title, .{ .kind = .strong, .width = .{ .grow = 1 } });
    const closed = closable and try buttons.button(ui, theme, .{ .name = "close" }, "Fechar", .{ .kind = .quiet, .dense = true });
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
    try entries(ui, theme, context, view.entries, scroll, false);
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
    .{ .title = "Data", .width = .{ .fixed = 88 } },
    .{ .title = "Descrição" },
    .{ .title = "Valor", .width = .{ .fixed = 104 }, .alignment = .right },
};

/// The transactions, the latest first, on the day each counts; "Nenhum lançamento" when there is none. With `bar`, a
/// scroll bar always in sight at the right of them.
// parameters: 6
pub fn entries(ui: *Ui, theme: *const themes.Theme, context: *const Context, found: []const sums.Entry, scroll: *lists.Scroll, bar: bool) !void {
    if (found.len == 0) return texts.label(ui, theme, .{ .name = "none" }, "Nenhum lançamento", .{ .kind = .muted, .width = .{ .grow = 1 } });
    const key: uis.Key = .{ .name = "entries" };
    const open = if (bar) &tables.beginBar else &tables.begin;
    const range = try open(ui, theme, key, &columns, scroll, found.len);
    for (found[range.first..range.end], range.first..) |entry, index| {
        _ = try tables.row(ui, theme, index, false);
        const leg = entry.legs[0];
        try tables.cell(ui, theme, &columns, 0, try contexts.day(context.scratch, entry.transaction.effective(leg)));
        try tables.cell(ui, theme, &columns, 1, try describe(context, entry.transaction, leg));
        try tables.cell(ui, theme, &columns, 2, try context.amount(entry.value));
        try tables.endRow(ui);
    }
    if (bar) try tables.endBar(ui) else try tables.end(ui);
}

/// The description, with the installment of a purchase in installments ("Geladeira (3/10)").
fn describe(context: *const Context, transaction: model.Transaction, leg: model.Leg) ![]const u8 {
    const installment = leg.installment orelse return transaction.shown();
    return std.fmt.allocPrint(context.scratch, "{s} ({d}/{d})", .{ transaction.shown(), installment, transaction.installments });
}
