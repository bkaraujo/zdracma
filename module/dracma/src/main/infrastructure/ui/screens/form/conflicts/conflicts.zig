//! The functions of `screens/form/conflicts`; the types name the ones that are their methods.
const model = @import("domain/ledger.zig").transaction;
const Transaction = model.Transaction;
const messages = @import("domain/shared.zig").messages;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const types = @import("infrastructure/ui/screens/form/conflicts/types.zig");
const Conflicts = types.Conflicts;
const actions = @import("infrastructure/ui/shell.zig").actions;
const themes = @import("infrastructure/ui/toolkit.zig").theme;
const Theme = themes.Theme;
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const Ui = uis.Ui;
const tables = @import("infrastructure/ui/widgets.zig").table;
const texts = @import("infrastructure/ui/widgets.zig").text;

/// The columns of the table: the day, the entry, why it is held and its value.
const columns = [_]tables.Column{
    .{ .title = messages.text("conflicts.ui.day"), .width = .{ .fixed = 120 } },
    .{ .title = messages.text("conflicts.ui.entry") },
    .{ .title = messages.text("conflicts.ui.reason"), .width = .{ .fixed = 220 } },
    .{ .title = messages.text("conflicts.ui.amount"), .width = .{ .fixed = 130 }, .alignment = .right },
};

pub fn build(self: *Conflicts, ui: *Ui, theme: *const Theme, context: *Context) !void {
    const held = context.book.replica.held.all();
    _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.medium) });
    try texts.label(ui, theme, .{ .name = "explained" }, messages.text("conflicts.ui.explained"), .{ .kind = .muted, .width = .{ .grow = 1 } });
    if (held.len == 0) {
        try texts.label(ui, theme, .{ .name = "none" }, messages.text("conflicts.ui.none"), .{ .kind = .strong });
    } else try table(self, ui, theme, context, held);
    if (current(self, context)) |transaction| try foot(self, ui, theme, context, transaction);
    try ui.close();
}

pub fn overlays(self: *Conflicts, ui: *Ui, theme: *const Theme, context: *Context) !void {
    const transaction = current(self, context) orelse return;
    if (!try self.discard.build(ui, theme, context, transaction)) return;
    if (try actions.discard(context.book, context.scratch, transaction.id)) |refused| {
        self.discard.open = false;
        return refuse(self, context, refused);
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

    const ids = @import("domain/shared.zig").id;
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

    const buttons = @import("infrastructure/ui/widgets.zig").button;
    if (try buttons.button(ui, theme, .{ .name = "discard" }, messages.text("conflicts.ui.discard"), .{})) self.discard.open = true;
    const again = try buttons.button(ui, theme, .{ .name = "retry" }, messages.text("conflicts.ui.retry"), .{ .kind = .primary });
    try ui.close();
    if (!again) return;
    self.said = .{};
    if (try actions.retry(context.book, context.scratch, transaction)) |refused| try refuse(self, context, refused);
}

/// The screen has no line of its own for it: it shows as a notice.
fn refuse(self: *Conflicts, context: *const Context, refused: anytype) !void {
    self.said.set(try context.refusal(refused));
    context.warn(self.said.text());
}

/// Why it is held: an account that is gone, or else the month closed.
pub fn reason(context: *const Context, transaction: Transaction) []const u8 {
    for (transaction.legs) |leg| {
        if (context.chart().find(leg.account) == null) return messages.text("conflicts.ui.reason.account_deleted");
    }
    return messages.text("conflicts.ui.reason.month_closed");
}
