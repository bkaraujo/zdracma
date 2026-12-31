// imports: 12
//! Conflitos: the transactions written on another device that fell into a month already closed or into an account
//! deleted. They are out of the balances until resolved: written again (once the month is reopened) or discarded,
//! after asking.
const model = @import("domain/ledger.zig").transaction;
const Transaction = model.Transaction;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const messages = @import("domain/shared.zig").messages;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const discards = @import("infrastructure/ui/screens/dialog/conflict_discard.zig");
const actions = @import("infrastructure/ui/shell/actions.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const Theme = themes.Theme;
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const lists = @import("infrastructure/ui/widgets/list.zig");
const tables = @import("infrastructure/ui/widgets/table.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// The columns of the table: the day, the entry, why it is held and its value.
const columns = [_]tables.Column{
    .{ .title = messages.text("conflicts.ui.day"), .width = .{ .fixed = 120 } },
    .{ .title = messages.text("conflicts.ui.entry") },
    .{ .title = messages.text("conflicts.ui.reason"), .width = .{ .fixed = 220 } },
    .{ .title = messages.text("conflicts.ui.amount"), .width = .{ .fixed = 130 }, .alignment = .right },
};

/// The screen between frames: `chosen` is the held transaction the foot acts on.
pub const Conflicts = struct {
    chosen: ?Id = null,
    discard: discards.Discard = .{},
    said: contexts.Note = .{},
    scroll: lists.Scroll = .{},

    pub fn build(self: *Conflicts, ui: *Ui, theme: *const Theme, context: *Context) !void {
        const held = context.book.replica.held.all();
        _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.medium) });
        try texts.label(ui, theme, .{ .name = "explained" }, messages.text("conflicts.ui.explained"), .{ .kind = .muted, .width = .{ .grow = 1 } });
        if (held.len == 0) {
            try texts.label(ui, theme, .{ .name = "none" }, messages.text("conflicts.ui.none"), .{ .kind = .strong });
        } else try self.table(ui, theme, context, held);
        if (self.current(context)) |transaction| try self.foot(ui, theme, context, transaction);
        try ui.close();
    }

    pub fn overlays(self: *Conflicts, ui: *Ui, theme: *const Theme, context: *Context) !void {
        const transaction = self.current(context) orelse return;
        if (!try self.discard.build(ui, theme, context, transaction)) return;
        if (try actions.discard(context.book, context.scratch, transaction.id)) |refused| {
            self.discard.open = false;
            return self.refuse(context, refused);
        }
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

        const buttons = @import("infrastructure/ui/widgets/button.zig");
        if (try buttons.button(ui, theme, .{ .name = "discard" }, messages.text("conflicts.ui.discard"), .{})) self.discard.open = true;
        const again = try buttons.button(ui, theme, .{ .name = "retry" }, messages.text("conflicts.ui.retry"), .{ .kind = .primary });
        try ui.close();
        if (!again) return;
        self.said = .{};
        if (try actions.retry(context.book, context.scratch, transaction)) |refused| try self.refuse(context, refused);
    }

    /// The screen has no line of its own for it: it shows as a notice.
    fn refuse(self: *Conflicts, context: *const Context, refused: anytype) !void {
        self.said.set(try context.refusal(refused));
        context.warn(self.said.text());
    }
};

/// Why it is held: an account that is gone, or else the month closed.
pub fn reason(context: *const Context, transaction: Transaction) []const u8 {
    for (transaction.legs) |leg| {
        if (context.chart().find(leg.account) == null) return messages.text("conflicts.ui.reason.account_deleted");
    }
    return messages.text("conflicts.ui.reason.month_closed");
}
