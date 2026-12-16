// imports: 13
//! Memória de cálculo: what a value of a report is made of. Its figures, one per line down to the value itself, and
//! the transactions behind it. Shown in a dialog (`dialog`) or in the side panel of detail (`panel`), the one style
//! every screen uses to detail a value at the right.
const std = @import("std");
const ids = @import("domain/id.zig");
const date = @import("domain/date.zig");
const sums = @import("domain/report/sums.zig");
const model = @import("domain/accounting/transaction.zig");
const uis = @import("ui/ui.zig");
const themes = @import("ui/theme.zig");
const texts = @import("ui/widgets/text.zig");
const buttons = @import("ui/widgets/button.zig");
const lists = @import("ui/widgets/list.zig");
const tables = @import("ui/widgets/table.zig");
const contexts = @import("app/screens/context.zig");
const Context = contexts.Context;
const Ui = uis.Ui;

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

/// The memory over the screen, the figures at the left and the transactions at the right. True to close it.
pub fn dialog(ui: *Ui, theme: *const themes.Theme, context: *const Context, view: View, scroll: *lists.Scroll) !bool {
    const dialogs = @import("ui/widgets/dialog.zig");
    var close = try dialogs.begin(ui, theme, .{ .name = "memory" }, view.title, 920);
    _ = try ui.open(.{ .name = "body" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
    _ = try ui.open(.{ .name = "figures" }, .{ .width = .{ .fixed = ui.px(280) }, .gap = ui.px(theme.space.small) });
    try lines(ui, theme, view.lines);
    try ui.close();
    _ = try ui.open(.{ .name = "lines" }, .{ .width = .{ .grow = 1 }, .height = .{ .fixed = ui.px(360) } });
    try entries(ui, theme, context, view.entries, scroll);
    try ui.close();
    try ui.close();
    try dialogs.actions(ui, theme);
    if (try buttons.button(ui, theme, .{ .name = "close" }, "Fechar", .{ .kind = .primary })) close = true;
    try ui.close();
    try dialogs.end(ui);
    return close;
}

/// Opens the side panel of detail: a column at the right, its title and, when `closable`, a button to close it
/// (true when pressed). Its content goes before `end`.
pub fn begin(ui: *Ui, theme: *const themes.Theme, key: uis.Key, title: []const u8, closable: bool) !bool {
    const padding: uis.Insets = .symmetric(ui.px(theme.space.large), ui.px(14));
    const box: uis.Box = .{ .width = .{ .fixed = ui.px(360) }, .height = .{ .grow = 1 }, .padding = padding, .gap = ui.px(theme.space.medium) };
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
    .{ .title = "Data", .width = .{ .fixed = 88 } },
    .{ .title = "Descrição" },
    .{ .title = "Valor", .width = .{ .fixed = 104 }, .alignment = .right },
};

/// The transactions, the latest first, on the day each counts; "Nenhum lançamento" when there is none.
fn entries(ui: *Ui, theme: *const themes.Theme, context: *const Context, found: []const sums.Entry, scroll: *lists.Scroll) !void {
    if (found.len == 0) return texts.label(ui, theme, .{ .name = "none" }, "Nenhum lançamento", .{ .kind = .muted, .width = .{ .grow = 1 } });
    const range = try tables.begin(ui, theme, .{ .name = "entries" }, &columns, scroll, found.len);
    for (found[range.first..range.end], range.first..) |entry, index| {
        _ = try tables.row(ui, theme, index, false);
        const leg = entry.legs[0];
        try tables.cell(ui, theme, &columns, 0, try contexts.day(context.scratch, entry.transaction.effective(leg)));
        try tables.cell(ui, theme, &columns, 1, try describe(context, entry.transaction, leg));
        try tables.cell(ui, theme, &columns, 2, try context.amount(entry.value));
        try tables.endRow(ui);
    }
    try tables.end(ui);
}

/// The description, with the installment of a purchase in installments ("Geladeira (3/10)").
fn describe(context: *const Context, transaction: model.Transaction, leg: model.Leg) ![]const u8 {
    const installment = leg.installment orelse return transaction.shown();
    return std.fmt.allocPrint(context.scratch, "{s} ({d}/{d})", .{ transaction.shown(), installment, transaction.installments });
}
