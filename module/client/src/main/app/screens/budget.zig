// imports: 14
//! Orçamento: what each income and expense account plans month by month in the year of the top bar, the groups adding
//! up their accounts, with the year's total and what was realized the year before; the result (income less expense)
//! at the foot. Previsto and realizado in cards. A click on a month of an account without subaccounts sets its value.
const std = @import("std");
const ids = @import("domain/id.zig");
const kind = @import("domain/accounting/kind.zig");
const money = @import("domain/money.zig");
const evolutions = @import("domain/report/evolution.zig");
const uis = @import("ui/ui.zig");
const themes = @import("ui/theme.zig");
const grids = @import("ui/widgets/grid.zig");
const contexts = @import("app/screens/context.zig");
const forms = @import("app/screens/budget_form.zig");
const Context = contexts.Context;
const Ui = uis.Ui;
const Id = ids.Id;
const Money = money.Money;

/// The plan of the year: for each account (income, then expense, each root before its descendants), the months, and
/// what was realized in the year before and in this one.
const Plan = struct { accounts: []const Id, months: []const [12]Money, before: []const Money, realized: []const Money };

pub const Budget = struct {
    scroll: grids.Scroll = .{},
    form: forms.Form = .{},
    /// Why a click set nothing.
    said: []const u8 = "",

    pub fn build(self: *Budget, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        const plan = try planOf(context);
        _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        try figures(ui, theme, context, &plan);

        const texts = @import("ui/widgets/text.zig");
        if (self.said.len > 0) try texts.label(ui, theme, .{ .name = "said" }, self.said, .{ .kind = .muted });
        var shown: std.ArrayList(?Id) = .empty;
        const rows = try rowsOf(theme, context, &plan, &shown);
        const before = try std.fmt.allocPrint(context.scratch, "Real. {d}", .{context.period.year - 1});
        var titles: [14][]const u8 = contexts.months ++ [_][]const u8{ "Total", "" };
        titles[13] = before;
        const spec: grids.Spec = .{ .head = "Conta", .titles = &titles };
        const picked = try grids.grid(ui, theme, .{ .name = "grid" }, &self.scroll, spec, rows);
        if (picked) |at| self.pick(context, shown.items[at.row], at.column);
        try ui.close();
    }

    pub fn overlays(self: *Budget, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        _ = try self.form.build(ui, theme, context);
    }

    /// A month of an account without subaccounts opens the dialog.
    fn pick(self: *Budget, context: *const Context, account: ?Id, column: usize) void {
        const id = account orelse return;
        if (column >= 12) return;
        if (context.chart().hasChildren(id)) {
            self.said = "O orçamento é lançado nas contas sem subcontas; o grupo soma as suas.";
            return;
        }
        self.said = "";
        self.form.start(context, id, context.period.year, @intCast(column + 1));
    }
};

fn planned(flags: kind.Flags) bool {
    return flags.evolution;
}

fn planOf(context: *const Context) !Plan {
    const ledger = context.book.ledger();
    const year = context.period.year;
    const accounts = try evolutions.accountsUnder(ledger, context.scratch, planned);
    const months = try context.scratch.alloc([12]Money, accounts.len);
    for (months, accounts) |*row, account| {
        row.* = @splat(.zero);
        for (ledger.budgets.get(year).items) |item| {
            if (ledger.chart.within(item.account, account)) row[item.month - 1] = row[item.month - 1].plus(item.amount);
        }
    }
    return .{ .accounts = accounts, .months = months, .before = try totals(context, year - 1), .realized = try totals(context, year) };
}

// coverage: off
/// The realized of each account in `year`, in the order of the accounts: twelve months are never refused.
fn totals(context: *const Context, year: u16) ![]const Money {
    const spec: evolutions.Spec = .{ .first = .{ .year = year, .month = 1 }, .span = 12, .today = context.today };
    const found = switch (try evolutions.evolution(context.book.ledger(), context.scratch, spec)) {
        .done => |value| value,
        .refused => return error.NoReport,
    };
    const sums = try context.scratch.alloc(Money, found.rows.len);
    for (sums, found.rows) |*total, row| total.* = row.total;
    return sums;
}

fn sum(months: [12]Money) Money {
    var total: Money = .zero;
    for (months) |value| total = total.plus(value);
    return total;
}

/// The index of the root of `wanted`.
fn rootIndex(context: *const Context, plan: *const Plan, wanted: kind.Type) usize {
    for (plan.accounts, 0..) |id, index| {
        const account = context.chart().get(id);
        if (account.parent == null and account.type == wanted) return index;
    }
    return 0;
}

fn figures(ui: *Ui, theme: *const themes.Theme, context: *Context, plan: *const Plan) !void {
    const income = sum(plan.months[rootIndex(context, plan, .income)]);
    const expense_index = rootIndex(context, plan, .expense);
    const expense = sum(plan.months[expense_index]);
    const net = income.minus(expense);
    const realized = plan.realized[expense_index];
    const p = theme.palette;
    _ = try ui.open(.{ .name = "figures" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .stretch, .gap = ui.px(theme.space.large) });

    const cards = @import("ui/widgets/card.zig");
    try cards.stat(ui, theme, .{ .name = "income" }, .{ .label = "Receitas previstas", .value = try context.amount(income), .color = p.positive });
    try cards.stat(ui, theme, .{ .name = "expense" }, .{ .label = "Despesas previstas", .value = try context.amount(expense), .color = p.negative });
    const color = if (net.cents < 0) p.negative else p.positive;
    try cards.stat(ui, theme, .{ .name = "result" }, .{ .label = "Resultado previsto", .value = try context.amount(net), .color = color });
    const note = try std.fmt.allocPrint(context.scratch, "{s} do previsto", .{try contexts.percent(context.scratch, realized.cents, expense.cents)});
    try cards.stat(ui, theme, .{ .name = "realized" }, .{ .label = "Despesas realizadas", .value = try context.amount(realized), .note = note });
    try ui.close();
}

/// The rows of the accounts that have the search, and the result; `shown` gets the account of each (none for the result).
fn rowsOf(theme: *const themes.Theme, context: *Context, plan: *const Plan, shown: *std.ArrayList(?Id)) ![]const grids.Row {
    var rows: std.ArrayList(grids.Row) = .empty;

    const statements = @import("app/screens/statement.zig");
    for (plan.accounts, plan.months, plan.before) |id, months, before| {
        const name = context.name(id);
        if (!context.matches(name)) continue;
        const depth = context.depth(id);
        const dot = if (depth == 1) statements.colorOf(context, id) else null;
        const cells = try cellsOf(context, months, before, null);
        try rows.append(context.scratch, .{ .name = name, .depth = depth, .strong = depth == 0, .dot = dot, .cells = cells });
        try shown.append(context.scratch, id);
    }
    try rows.append(context.scratch, try resultRow(theme, context, plan));
    try shown.append(context.scratch, null);
    return rows.items;
}

/// The months, the total and the year before, in `color` when given.
fn cellsOf(context: *Context, months: [12]Money, before: Money, color: ?uis.Color) ![]const grids.Cell {
    const cells = try context.scratch.alloc(grids.Cell, 14);
    for (months, 0..) |value, index| cells[index] = .{ .text = try context.amount(value), .color = color };
    cells[12] = .{ .text = try context.amount(sum(months)), .color = color };
    cells[13] = .{ .text = try context.amount(before), .color = color };
    return cells;
}

/// Income less expense, month by month.
fn resultRow(theme: *const themes.Theme, context: *Context, plan: *const Plan) !grids.Row {
    const income = rootIndex(context, plan, .income);
    const expense = rootIndex(context, plan, .expense);
    var months: [12]Money = undefined;
    for (&months, plan.months[income], plan.months[expense]) |*value, in, out| value.* = in.minus(out);
    const before = plan.before[income].minus(plan.before[expense]);
    const color = if (sum(months).cents < 0) theme.palette.negative else theme.palette.positive;
    return .{ .name = "Resultado", .strong = true, .cells = try cellsOf(context, months, before, color) };
}
