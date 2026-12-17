// imports: 12
//! Conflitos: the transactions written on another device that fell into a month already closed or into an account
//! deleted. They are out of the balances until resolved: written again (once the month is reopened) or discarded,
//! after asking.
const std = @import("std");

const actions = @import("infrastructure/ui/shell/actions.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const model = @import("domain/ledger/transaction.zig");
const Transaction = model.Transaction;
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const Theme = themes.Theme;
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const buttons = @import("infrastructure/ui/widgets/button.zig");
const lists = @import("infrastructure/ui/widgets/list.zig");
const tables = @import("infrastructure/ui/widgets/table.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

const columns = [_]tables.Column{
    .{ .title = "Data", .width = .{ .fixed = 120 } },
    .{ .title = "Lançamento" },
    .{ .title = "Motivo", .width = .{ .fixed = 220 } },
    .{ .title = "Valor", .width = .{ .fixed = 130 }, .alignment = .right },
};

const explained = "Lançamentos feitos em outro aparelho que caíram em mês já fechado ou em conta apagada. " ++
    "Ficam fora dos saldos até você decidir.";

pub const Conflicts = struct {
    chosen: ?Id = null,
    /// Descartar was pressed: the dialog asks first.
    confirming: bool = false,
    said: contexts.Note = .{},
    scroll: lists.Scroll = .{},

    pub fn build(self: *Conflicts, ui: *Ui, theme: *const Theme, context: *Context) !void {
        const held = context.book.replica.held.all();
        _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.medium) });
        try texts.label(ui, theme, .{ .name = "explained" }, explained, .{ .kind = .muted, .width = .{ .grow = 1 } });
        if (self.said.len > 0) try texts.label(ui, theme, .{ .name = "said" }, self.said.text(), .{ .color = theme.palette.negative });
        if (held.len == 0) {
            try texts.label(ui, theme, .{ .name = "none" }, "Nenhum conflito.", .{ .kind = .strong });
        } else try self.table(ui, theme, context, held);
        if (self.current(context)) |transaction| try self.foot(ui, theme, context, transaction);
        try ui.close();
    }

    pub fn overlays(self: *Conflicts, ui: *Ui, theme: *const Theme, context: *Context) !void {
        if (!self.confirming) return;
        const transaction = self.current(context) orelse return;

        const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
        if (try dialogs.begin(ui, theme, .{ .name = "discard" }, "Descartar lançamento", 480)) self.confirming = false;
        const question = try std.fmt.allocPrint(context.scratch, "Descartar \"{s}\"? Ele não volta.", .{transaction.shown()});
        try texts.label(ui, theme, .{ .name = "question" }, question, .{ .width = .{ .grow = 1 } });
        try dialogs.actions(ui, theme);
        if (try buttons.button(ui, theme, .{ .name = "cancel" }, "Cancelar", .{})) self.confirming = false;
        const confirmed = try buttons.button(ui, theme, .{ .name = "confirm" }, "Descartar", .{ .kind = .primary });
        try ui.close();
        try dialogs.end(ui);
        if (!confirmed) return;
        try actions.discard(context.book, context.scratch, transaction.id);
        self.* = .{};
    }

    /// The transaction chosen, while it is still held.
    fn current(self: *const Conflicts, context: *Context) ?Transaction {
        const id = self.chosen orelse return null;
        const found = context.book.replica.held.find(id) orelse return null;
        return found.*;
    }

    fn table(self: *Conflicts, ui: *Ui, theme: *const Theme, context: *Context, held: []const Transaction) !void {
        const range = try tables.begin(ui, theme, .{ .name = "held" }, &columns, &self.scroll, held.len);
        for (held[range.first..range.end], range.first..) |transaction, row| {
            const picked = if (self.chosen) |id| ids.eql(id, transaction.id) else false;
            if ((try tables.row(ui, theme, row, picked)).clicked) self.chosen = transaction.id;
            try tables.cell(ui, theme, &columns, 0, try contexts.day(context.scratch, transaction.date));
            try tables.cell(ui, theme, &columns, 1, transaction.shown());
            try tables.cell(ui, theme, &columns, 2, reason(context, transaction));
            try tables.cell(ui, theme, &columns, 3, try context.amount(transaction.amount()));
            try tables.endRow(ui);
        }
        try tables.end(ui);
    }

    /// What to do with the transaction chosen.
    fn foot(self: *Conflicts, ui: *Ui, theme: *const Theme, context: *Context, transaction: Transaction) !void {
        _ = try ui.open(.{ .name = "foot" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .center, .gap = ui.px(theme.space.medium) });
        try texts.label(ui, theme, .{ .name = "chosen" }, transaction.shown(), .{ .kind = .strong, .width = .{ .grow = 1 } });
        if (try buttons.button(ui, theme, .{ .name = "discard" }, "Descartar", .{})) self.confirming = true;
        const again = try buttons.button(ui, theme, .{ .name = "retry" }, "Gravar de novo", .{ .kind = .primary });
        try ui.close();
        if (!again) return;
        self.said = .{};
        if (try actions.retry(context.book, context.scratch, transaction)) self.said.set(still);
    }
};

const still = "Continua retido: reabra o mês fechado ou recrie a conta apagada e grave de novo.";

/// Why it is held: an account that is gone, or else the month closed.
pub fn reason(context: *const Context, transaction: Transaction) []const u8 {
    for (transaction.legs) |leg| {
        if (context.chart().find(leg.account) == null) return "Conta apagada";
    }
    return "Mês fechado";
}
