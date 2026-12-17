// imports: 14
//! The drawer of an entry, at the right over the statement: valor, data, situação, the legs, the installments and the
//! note; and what can be done to it: Editar (an entry of two legs, paid at once), Estornar, Excluir.
const std = @import("std");

const actions = @import("infrastructure/ui/shell/actions.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const entries = @import("infrastructure/ui/screens/dialog/entry_form.zig");
const model = @import("domain/ledger/transaction.zig");
const Transaction = model.Transaction;
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const texts = @import("infrastructure/ui/widgets/text.zig");

pub const Drawer = struct {
    /// The entry shown; null when closed.
    shown: ?Id = null,
    said: contexts.Note = .{},

    pub fn show(self: *Drawer, id: Id) void {
        self.* = .{ .shown = id };
    }

    /// Over the shell, at the root. `account` is the statement's, for Editar.
    // parameters: 6
    pub fn build(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *Context, entry: *entries.Entry, account: Id) !void {
        const id = self.shown orelse return;
        const found = context.book.ledger().transactions.find(id) orelse {
            self.shown = null;
            return;
        };
        _ = try ui.open(.{ .name = "drawer" }, .{ .layer = true, .axis = .row, .justify = .end });
        try ui.paint(.{ .fill = .{ .color = theme.palette.scrim } });
        const outside = try ui.interact(.{});
        ui.trapFocus();
        if (outside.clicked or ui.input.take(.escape, .{})) self.shown = null;
        const padding = ui.px(theme.space.huge);
        const width: uis.Size = .{ .fixed = ui.px(400) };
        const panel: uis.Box = .{ .width = width, .height = .{ .grow = 1 }, .padding = .all(padding), .gap = ui.px(theme.space.large) };
        _ = try ui.open(.{ .name = "panel" }, panel);
        try ui.paint(.{ .fill = .{ .color = theme.palette.raised } });
        _ = try ui.interact(.{});
        try texts.label(ui, theme, .{ .name = "title" }, found.shown(), .{ .kind = .title, .width = .{ .grow = 1 } });
        try facts(ui, theme, context, found);
        try legs(ui, theme, context, found);
        if (found.note) |note| try fact(ui, theme, "note", "Observação", note);
        if (self.said.len > 0) try texts.label(ui, theme, .{ .name = "said" }, self.said.text(), .{ .color = theme.palette.negative });
        try self.tools(ui, theme, context, .{ .entry = entry, .account = account, .found = found });
        try ui.close();
        try ui.close();
    }

    const Target = struct { entry: *entries.Entry, account: Id, found: *const Transaction };

    fn tools(self: *Drawer, ui: *Ui, theme: *const themes.Theme, context: *Context, target: Target) !void {
        const found = target.found;
        _ = try ui.open(.{ .name = "actions" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.medium) });

        const buttons = @import("infrastructure/ui/widgets/button.zig");
        if (editable(found) and try buttons.button(ui, theme, .{ .name = "edit" }, "Editar", .{})) {
            try target.entry.change(context, target.account, found);
            self.shown = null;
        }
        if (found.status() != .whole and try buttons.button(ui, theme, .{ .name = "reverse" }, "Estornar", .{})) try self.reverse(context, found);
        if (try buttons.button(ui, theme, .{ .name = "delete" }, "Excluir", .{ .kind = .quiet })) try self.delete(context, found.id);
        try ui.close();
    }

    /// Every installment, credited today.
    fn reverse(self: *Drawer, context: *Context, found: *const Transaction) !void {
        const reversals = @import("domain/ledger/reversal.zig");
        var days: std.ArrayList(reversals.Day) = .empty;
        for (try found.only(context.scratch, .purchase)) |leg| {
            if (leg.direction != .incoming) continue;
            try days.append(context.scratch, .{ .installment = leg.number(), .day = context.today });
        }
        const spec: reversals.ReverseSpec = .{ .id = found.id, .days = days.items, .source = .{ .random = context.book.io } };
        try self.answer(context, try actions.reverseTransaction(context.book, context.scratch, spec));
    }

    fn delete(self: *Drawer, context: *Context, id: Id) !void {
        try self.answer(context, try actions.deleteTransaction(context.book, context.scratch, id));
        if (self.said.len == 0) self.shown = null;
    }

    fn answer(self: *Drawer, context: *Context, refused: anytype) !void {
        if (refused) |found| self.said.set(try context.refusal(found)) else self.said.len = 0;
    }
};

/// Of two legs, paid at once: what the dialog of an entry can show.
pub fn editable(found: *const Transaction) bool {
    return !found.installed() and found.legs.len == 2;
}

fn facts(ui: *Ui, theme: *const themes.Theme, context: *const Context, found: *const Transaction) !void {
    try fact(ui, theme, "value", "Valor", try context.amount(found.amount()));
    try fact(ui, theme, "day", "Data", try contexts.day(context.scratch, found.date));
    _ = try ui.open(.{ .name = "status" }, .{ .axis = .row, .gap = ui.px(theme.space.medium), .cross = .center });
    try texts.label(ui, theme, .{ .name = "label" }, "Situação", .{ .kind = .muted, .width = .{ .fixed = ui.px(110) } });

    const badges = @import("infrastructure/ui/widgets/badge.zig");
    const tone: badges.Tone = if (found.realized) .positive else .warning;
    try badges.badge(ui, theme, .{ .name = "badge" }, if (found.realized) "Realizado" else "Planejado", tone);
    if (found.status() != .none) try badges.badge(ui, theme, .{ .name = "reversed" }, "Estornado", .negative);
    try ui.close();
    if (!found.installed()) return;
    try fact(ui, theme, "plan", "Parcelas", try std.fmt.allocPrint(context.scratch, "{d}", .{found.installments}));
}

/// The legs of the purchase: account, and the value in or out.
fn legs(ui: *Ui, theme: *const themes.Theme, context: *const Context, found: *const Transaction) !void {
    try texts.label(ui, theme, .{ .name = "legs_label" }, "Pernas", .{ .kind = .tag });
    _ = try ui.open(.{ .name = "legs" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
    for (found.legs, 0..) |leg, index| {
        if (leg.kind != .purchase or leg.number() > 1) continue;
        _ = try ui.open(.{ .index = index }, .{ .axis = .row, .width = .{ .grow = 1 } });
        try texts.label(ui, theme, .{ .name = "account" }, context.name(leg.account), .{ .width = .{ .grow = 1 } });
        const signed = if (leg.direction == .incoming) leg.amount.cents else -leg.amount.cents;
        const color = if (signed < 0) theme.palette.negative else theme.palette.positive;
        try texts.label(ui, theme, .{ .name = "value" }, try contexts.cents(context.scratch, signed), .{ .color = color });
        try ui.close();
    }
    try ui.close();
}

// parameters: 5
fn fact(ui: *Ui, theme: *const themes.Theme, comptime name: []const u8, title: []const u8, value: []const u8) !void {
    _ = try ui.open(.{ .name = name }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.medium) });
    try texts.label(ui, theme, .{ .name = "label" }, title, .{ .kind = .muted, .width = .{ .fixed = ui.px(110) } });
    try texts.label(ui, theme, .{ .name = "value" }, value, .{ .width = .{ .grow = 1 } });
    try ui.close();
}
