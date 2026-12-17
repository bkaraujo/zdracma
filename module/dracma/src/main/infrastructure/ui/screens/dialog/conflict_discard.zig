//! The dialog over Conflitos that asks before a held transaction is discarded: it does not come back.
const std = @import("std");

const Context = @import("infrastructure/ui/screens/context.zig").Context;
const Transaction = @import("domain/ledger/transaction.zig").Transaction;
const Theme = @import("infrastructure/ui/toolkit/theme.zig").Theme;
const Ui = @import("infrastructure/ui/toolkit/ui.zig").Ui;
const buttons = @import("infrastructure/ui/widgets/button.zig");
const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

pub const Discard = struct {
    /// Descartar was pressed: the dialog asks first.
    open: bool = false,

    /// Asks about `transaction`; true when Descartar was confirmed.
    pub fn build(self: *Discard, ui: *Ui, theme: *const Theme, context: *const Context, transaction: Transaction) !bool {
        if (!self.open) return false;
        if (try dialogs.begin(ui, theme, .{ .name = "discard" }, "Descartar lançamento", 480)) self.open = false;
        const question = try std.fmt.allocPrint(context.scratch, "Descartar \"{s}\"? Ele não volta.", .{transaction.shown()});
        try texts.label(ui, theme, .{ .name = "question" }, question, .{ .width = .{ .grow = 1 } });
        try dialogs.actions(ui, theme);
        if (try buttons.button(ui, theme, .{ .name = "cancel" }, "Cancelar", .{})) self.open = false;
        const confirmed = try buttons.button(ui, theme, .{ .name = "confirm" }, "Descartar", .{ .kind = .primary });
        try ui.close();
        try dialogs.end(ui);
        return confirmed;
    }
};
