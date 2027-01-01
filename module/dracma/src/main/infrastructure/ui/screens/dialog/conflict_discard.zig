//! The dialog over Conflitos that asks before a held transaction is discarded: it does not come back.
const std = @import("std");

const Transaction = @import("domain/ledger.zig").transaction.Transaction;
const Context = @import("infrastructure/ui/screens/context.zig").Context;
const Theme = @import("infrastructure/ui/toolkit.zig").theme.Theme;
const Ui = @import("infrastructure/ui/toolkit.zig").ui.Ui;

/// The dialog between frames; the transaction it asks about is given by the screen.
pub const Discard = struct {
    /// Descartar was pressed: the dialog asks first.
    open: bool = false,

    /// Asks about `transaction`; true when Descartar was confirmed.
    pub fn build(self: *Discard, ui: *Ui, theme: *const Theme, context: *const Context, transaction: Transaction) !bool {
        if (!self.open) return false;

        const dialogs = @import("infrastructure/ui/widgets.zig").dialog;

        const messages = @import("domain/shared.zig").messages;
        if (try dialogs.begin(ui, theme, .{ .name = "discard" }, messages.text("conflicts.ui.discard.title"), 480)) self.open = false;
        const name = transaction.shown();
        const question = try messages.fill(context.scratch, "conflicts.ui.discard.question", &.{.{ .name = "name", .value = .{ .text = name } }});

        const texts = @import("infrastructure/ui/widgets.zig").text;
        try texts.label(ui, theme, .{ .name = "question" }, question, .{ .width = .{ .grow = 1 } });
        try dialogs.foot(ui);
        try dialogs.actions(ui, theme);

        const buttons = @import("infrastructure/ui/widgets.zig").button;
        if (try buttons.button(ui, theme, .{ .name = "cancel" }, messages.text("ui.common.cancel"), .{})) self.open = false;
        const confirmed = try buttons.button(ui, theme, .{ .name = "confirm" }, messages.text("conflicts.ui.discard"), .{ .kind = .primary });
        try ui.close();
        try dialogs.end(ui);
        return confirmed;
    }
};
