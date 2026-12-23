// imports: 16
//! Orçamento: what each income and expense account plans month by month in the year of the top bar, the groups adding
//! up their accounts, with the year's total and what was realized the year before; the result (income less expense)
//! at the foot. Previsto and realizado in cards. A month of an account without subaccounts is edited in its own cell,
//! as in a spreadsheet (`ui/widgets/cell.zig`): Enter, Tab and the arrows save it and go to the next one, Control+Enter
//! saves it for the months after it too, Escape gives up, a click elsewhere saves it.
const std = @import("std");

const kind = @import("domain/ledger/kind.zig");
const evolutions = @import("domain/reporting/evolution.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const money = @import("domain/shared/money.zig");
const Money = money.Money;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const kepts = @import("infrastructure/ui/screens/form/kept.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const cell = @import("infrastructure/ui/widgets/cell.zig");
const grids = @import("infrastructure/ui/widgets/grid.zig");

/// The plan of the year: for each account (income, then expense, each root before its descendants), the months, and
/// what was realized in the year before and in this one.
const Plan = struct { accounts: []const Id, months: []const [12]Money, before: []const Money, realized: []const Money };

/// The month of an account being edited, in the year it was opened in.
const Edit = struct { account: Id, year: u16, cell: cell.Editing };

const module_name: []const u8 = "dracma.infrastructure.ui.budget";

pub const Budget = struct {
    scroll: grids.Scroll = .{},
    editing: ?Edit = null,
    /// Why a click or an edit set nothing.
    said: contexts.Note = .{},
    /// The plan of the year and what was realized, kept until the ledger, the year or the day changes.
    computed: kepts.Kept(Plan),

    pub fn init(gpa: std.mem.Allocator) Budget {
        return .{ .computed = .init(gpa) };
    }

    pub fn deinit(self: *Budget) void {
        self.computed.deinit();
    }

    pub fn build(self: *Budget, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        const clock = @import("commons/clock.zig");
        var watch: clock.Stopwatch = .start();
        const plan = try self.computed.get(context, planOf);
        const planned_in = watch.lap();
        _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        try figures(ui, theme, context, plan);

        const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
        try dialogs.said(ui, theme, self.said.text());
        var shown: std.ArrayList(?Id) = .empty;
        const rows = try rowsOf(theme, context, plan, &shown);
        const listed = watch.lap();
        const before = try std.fmt.allocPrint(context.scratch, "Real. {d}", .{context.period.year - 1});
        var titles: [14][]const u8 = contexts.months ++ [_][]const u8{ "Total", "" };
        titles[13] = before;
        const spec: grids.Spec = .{ .head = "Conta", .titles = &titles, .edit = self.place(context, shown.items) };
        const picked = try grids.grid(ui, theme, .{ .name = "grid" }, &self.scroll, spec, rows);
        const drawn = watch.lap();
        try self.settle(context, shown.items);
        if (picked) |at| if (self.editing == null) self.pick(context, shown.items, at);
        try ui.close();
        const timed = .{ planned_in, rows.len, listed, drawn };
        if (context.timed) watch.trace(module_name, "budget: plan in {d} us, {d} rows in {d} us, grid in {d} us, saved", timed);
    }

    /// The cell being edited, on the row its account is shown on; none when the year changed or the search hid it.
    fn place(self: *Budget, context: *const Context, shown: []const ?Id) ?*cell.Editing {
        const edit = if (self.editing) |*edit| edit else return null;
        if (edit.year != context.period.year) return self.drop();
        for (shown, 0..) |account, row| {
            const id = account orelse continue;
            if (!ids.eql(id, edit.account)) continue;
            edit.cell.row = row;
            return &edit.cell;
        }
        return self.drop();
    }

    fn drop(self: *Budget) ?*cell.Editing {
        self.editing = null;
        return null;
    }

    /// What the person did with the cell: saved, it goes where the key said; refused, it stays open with the reason.
    fn settle(self: *Budget, context: *Context, shown: []const ?Id) !void {
        const edit = if (self.editing) |*edit| edit else return;
        switch (edit.cell.move) {
            .none => return,
            .cancel => {
                self.editing = null;
                self.said.len = 0;
                return;
            },
            else => {},
        }
        if (try save(context, edit)) |refused| {
            self.said.set(refused);
            edit.cell.reopen();
            return;
        }
        self.said.len = 0;
        self.editing = nextOf(context, shown, edit.*);
    }

    /// A month of an account without subaccounts opens in its cell.
    fn pick(self: *Budget, context: *const Context, shown: []const ?Id, at: grids.Pick) void {
        const account = shown[at.row] orelse return;
        if (at.column >= 12) return;
        if (context.chart().hasChildren(account)) {
            self.said.set("O orçamento é lançado nas contas sem subcontas; o grupo soma as suas.");
            return;
        }
        self.said.len = 0;
        self.editing = open(context, account, at.row, at.column);
    }
};

/// What `account` plans for the month of `column` in the year of the top bar, opened in its cell.
fn open(context: *const Context, account: Id, row: usize, column: usize) Edit {
    const year = context.period.year;
    const cents = plannedOf(context, account, year, @intCast(column + 1));
    return .{ .account = account, .year = year, .cell = .{ .row = row, .column = column, .cents = cents } };
}

fn plannedOf(context: *const Context, account: Id, year: u16, month: u8) i64 {
    for (context.book.ledger().budgets.get(year).items) |item| {
        if (item.month == month and ids.eql(item.account, account)) return item.amount.cents;
    }
    return 0;
}

/// Where the cell goes after it was saved: the next account without subaccounts up or down, the month beside it;
/// none past the edges, nor when it stays.
fn nextOf(context: *const Context, shown: []const ?Id, edit: Edit) ?Edit {
    const at = edit.cell;
    switch (at.move) {
        .up, .down => {
            const next = nextRow(context, shown, at.row, if (at.move == .up) -1 else 1) orelse return null;
            return open(context, next.account, next.row, at.column);
        },
        .left => return open(context, edit.account, at.row, std.math.sub(usize, at.column, 1) catch return null),
        .right => return if (at.column < 11) open(context, edit.account, at.row, at.column + 1) else null,
        else => return null,
    }
}

/// The next row, going `step`, of an account without subaccounts.
fn nextRow(context: *const Context, shown: []const ?Id, from: usize, step: isize) ?struct { row: usize, account: Id } {
    var row: isize = @intCast(from);
    while (true) {
        row += step;
        if (row < 0 or row >= shown.len) return null;
        const account = shown[@intCast(row)] orelse continue;
        if (!context.chart().hasChildren(account)) return .{ .row = @intCast(row), .account = account };
    }
}

/// Writes the year's budget with the figure of the cell in its month (and the months after it, with Control+Enter);
/// nothing when it is already so. The reason when refused.
fn save(context: *Context, edit: *const Edit) !?[]const u8 {
    const first: u8 = @intCast(edit.cell.column + 1);
    const last: u8 = if (edit.cell.move == .following) 12 else first;
    if (!changes(context, edit, first, last)) return null;

    const budgets = @import("domain/budget/budget.zig");
    var items: std.ArrayList(budgets.Item) = .empty;
    for (context.book.ledger().budgets.get(edit.year).items) |item| {
        const replaced = ids.eql(item.account, edit.account) and item.month >= first and item.month <= last;
        if (!replaced) try items.append(context.scratch, item);
    }
    if (edit.cell.cents != 0) {
        for (first..last + 1) |month| {
            try items.append(context.scratch, .{ .account = edit.account, .month = @intCast(month), .amount = .of(edit.cell.cents) });
        }
    }
    const budget: budgets.Budget = .{ .year = edit.year, .items = items.items };

    const actions = @import("infrastructure/ui/shell/actions.zig");
    const refused = try actions.saveBudget(context.book, context.scratch, budget) orelse return null;
    return try context.refusal(refused);
}

/// Whether a month from `first` to `last` plans other than the cell.
fn changes(context: *const Context, edit: *const Edit, first: u8, last: u8) bool {
    for (first..last + 1) |month| {
        if (plannedOf(context, edit.account, edit.year, @intCast(month)) != edit.cell.cents) return true;
    }
    return false;
}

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

    const cards = @import("infrastructure/ui/widgets/card.zig");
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

    const statements = @import("infrastructure/ui/screens/form/statement.zig");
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
