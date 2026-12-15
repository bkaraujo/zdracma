// imports: 12
//! The dialog that sets what an account plans for a month: the value (zero takes it off) and, if wanted, the same
//! value for the months after it in the year. The whole year's budget is written again.
const std = @import("std");
const ids = @import("domain/id.zig");
const budgets = @import("domain/budget/budget.zig");
const uis = @import("ui/ui.zig");
const themes = @import("ui/theme.zig");
const texts = @import("ui/widgets/text.zig");
const buttons = @import("ui/widgets/button.zig");
const dialogs = @import("ui/widgets/dialog.zig");
const moneys = @import("ui/widgets/money.zig");
const shells = @import("app/shell.zig");
const actions = @import("app/actions.zig");
const contexts = @import("app/screens/context.zig");
const Context = contexts.Context;
const Ui = uis.Ui;
const Id = ids.Id;

pub const Form = struct {
    open: bool = false,
    account: Id = @splat(0),
    year: u16 = 2000,
    /// 1 to 12.
    month: u8 = 1,
    cents: i64 = 0,
    following: bool = false,
    said: contexts.Note = .{},

    /// Opens on what `account` plans for `month` of `year`.
    pub fn start(self: *Form, context: *const Context, account: Id, year: u16, month: u8) void {
        var cents: i64 = 0;
        for (context.book.ledger().budgets.get(year).items) |item| {
            if (item.month == month and ids.eql(item.account, account)) cents = item.amount.cents;
        }
        self.* = .{ .open = true, .account = account, .year = year, .month = month, .cents = cents };
    }

    /// True when the budget changed.
    pub fn build(self: *Form, ui: *Ui, theme: *const themes.Theme, context: *Context) !bool {
        if (!self.open) return false;
        const title = try std.fmt.allocPrint(context.scratch, "Orçamento de {s}", .{context.name(self.account)});
        if (try dialogs.begin(ui, theme, .{ .name = "budget" }, title, 440)) self.open = false;
        const when = try std.fmt.allocPrint(context.scratch, "{s} de {d}", .{ shells.month_names[self.month - 1], self.year });
        try texts.label(ui, theme, .{ .name = "when" }, when, .{ .kind = .muted });
        const typed = try moneys.money(ui, theme, .{ .name = "value" }, &self.cents, .{});
        const rest = if (self.month == 12) "" else "Repetir nos meses seguintes do ano";
        if (rest.len > 0) _ = try buttons.checkbox(ui, theme, .{ .name = "following" }, &self.following, rest);
        if (self.said.len > 0) try texts.label(ui, theme, .{ .name = "said" }, self.said.text(), .{ .color = theme.palette.negative });
        try dialogs.actions(ui, theme);
        if (try buttons.button(ui, theme, .{ .name = "cancel" }, "Cancelar", .{})) self.open = false;
        const saved = try buttons.button(ui, theme, .{ .name = "save" }, "Salvar", .{ .kind = .primary });
        try ui.close();
        try dialogs.end(ui);
        if (!saved and !typed.submitted) return false;
        return self.save(context);
    }

    fn save(self: *Form, context: *Context) !bool {
        const last: u8 = if (self.following) 12 else self.month;
        var items: std.ArrayList(budgets.Item) = .empty;
        for (context.book.ledger().budgets.get(self.year).items) |item| {
            const replaced = ids.eql(item.account, self.account) and item.month >= self.month and item.month <= last;
            if (!replaced) try items.append(context.scratch, item);
        }
        if (self.cents != 0) {
            for (self.month..last + 1) |month| {
                try items.append(context.scratch, .{ .account = self.account, .month = @intCast(month), .amount = .of(self.cents) });
            }
        }
        const budget: budgets.Budget = .{ .year = self.year, .items = items.items };
        if (try actions.saveBudget(context.book, context.scratch, budget)) |refused| {
            self.said.set(try context.refusal(refused));
            return false;
        }
        self.open = false;
        return true;
    }
};
