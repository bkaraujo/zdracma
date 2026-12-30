//! Orçamento as the server computes it: what each account of income and expense plans month by month in a year, the
//! groups adding up their accounts, the year's total and what was realized the year before; the result (income less
//! expense) and the figures of the cards. And what a change of it writes: a month of an account (or the months after
//! it too), the realized of the year before copied, the year cleared; each the whole budget of the year, as the use
//! case of changes keeps it. The results live in `scratch` and borrow from the ledger: valid until it changes.
const std = @import("std");
const Allocator = std.mem.Allocator;

const budgets = @import("domain/budget/budget.zig");
const kinds = @import("domain/ledger/kind.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const evolutions = @import("domain/reporting/evolution.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const money = @import("domain/shared/money.zig");
const Money = money.Money;
const refusals = @import("domain/shared/refusal.zig");
const Refusal = refusals.Refusal;

/// A row of an account without subaccounts, which takes values; of a group, which adds up its own; the root of Despesas,
/// a title over its groups.
pub const Kind = enum { leaf, group, title };

/// A line of the table of Orçamento; a group has the sums of the accounts under it.
pub const Row = struct {
    id: Id,
    name: []const u8,
    depth: u8,
    kind: Kind,
    /// Of a group right under Despesas, as Plano de contas numbers them; 0 for the others.
    color: u32,
    months: [12]Money,
    total: Money,
    /// What was realized in the year before.
    before: Money,
};

/// Orçamento of a year. Only `rows` follows the search; the figures count every account.
pub const Budget = struct {
    year: u16,
    /// In the tree's order, Receitas then Despesas: the ones that have the search, and their groups.
    rows: []const Row,
    /// Income less expense, month by month; its total and that of the year before.
    result: [12]Money,
    total: Money,
    before: Money,
    income: Money,
    income_average: Money,
    expense: Money,
    expense_average: Money,
    /// The result in hundredths of a percent of the income; 0 without income.
    percent: i64,
    /// What was realized of Despesas in the year, and its share of what was planned, in hundredths of a percent.
    realized: Money = .zero,
    realized_share: i64 = 0,
};

/// The value of a month of an account; with `following`, of the months after it too. Zero takes the month out.
pub const Cell = struct { year: u16, account: Id, month: u8, amount: Money, following: bool };

/// Reads `ledger` and changes nothing: a change comes back as the budget to be saved.
pub const PlanningUseCase = struct {
    ledger: *const Ledger,

    pub fn budget(self: PlanningUseCase, scratch: Allocator, year: u16, search: []const u8) Allocator.Error!Budget {
        const tree = &self.ledger.chart;
        const accounts = try evolutions.accountsUnder(self.ledger, scratch, planned);
        const before = try realizedOf(self.ledger, scratch, year -| 1);

        const records = @import("application/usecases/records_use_case.zig");
        const records_case: records.RecordsUseCase = .{ .ledger = self.ledger };

        const entries = @import("application/usecases/entries_use_case.zig");
        const names: entries.EntriesUseCase = .{ .ledger = self.ledger };
        const shown = try records_case.shownOf(scratch, accounts, search);
        var rows: std.ArrayList(Row) = .empty;
        var result: Budget = .{
            .year = year, .rows = &.{}, .result = @splat(.zero), .total = .zero, .before = .zero, .income = .zero, .income_average = .zero,
            .expense = .zero, .expense_average = .zero, .percent = 0,
        };
        for (accounts, before) |id, realized| {
            const account = tree.get(id);
            const months = self.monthsOf(year, id);
            if (account.parent == null) settle(&result, account.type, months, realized.total);
            if (!shown.contains(id)) continue;
            const kind = kindOf(tree, account);
            try rows.append(scratch, .{
                .id = id,
                .name = names.name(id),
                .depth = depthOf(tree, account),
                .kind = kind,
                .color = if (kind == .group) try records_case.colorOf(scratch, id) else 0,
                .months = months,
                .total = sum(months),
                .before = realized.total,
            });
        }
        result.rows = rows.items;
        result.total = result.income.minus(result.expense);
        result.income_average = result.income.halfUp(12);
        result.expense_average = result.expense.halfUp(12);
        result.percent = result.total.shareOf(result.income);
        result.realized = try self.spent(scratch, year);
        result.realized_share = result.realized.shareOf(result.expense);
        return result;
    }

    /// The budget of the year with the cell in its months; refused for a month out of the year or a value below zero.
    pub fn cell(self: PlanningUseCase, scratch: Allocator, asked: Cell) Allocator.Error!refusals.Outcome(budgets.Budget) {
        if (asked.month < 1 or asked.month > 12) return .{ .refused = Refusal.validation("budget.month.range") };
        if (asked.amount.cents < 0) return .{ .refused = Refusal.rule("budget.item.negative") };
        const last: u8 = if (asked.following) 12 else asked.month;
        var items: std.ArrayList(budgets.Item) = .empty;
        for (self.ledger.budgets.get(asked.year).items) |item| {
            const replaced = ids.eql(item.account, asked.account) and item.month >= asked.month and item.month <= last;
            if (!replaced) try items.append(scratch, item);
        }
        if (asked.amount.cents != 0) {
            for (asked.month..last + 1) |month| {
                try items.append(scratch, .{ .account = asked.account, .month = @intCast(month), .amount = asked.amount });
            }
        }
        return .{ .done = .{ .year = asked.year, .items = items.items } };
    }

    /// The budget of the year made of what each account without subaccounts realized in the year before, month by month;
    /// what realized nothing, or less, stays out.
    pub fn copied(self: PlanningUseCase, scratch: Allocator, year: u16) Allocator.Error!budgets.Budget {
        const tree = &self.ledger.chart;
        const accounts = try evolutions.accountsUnder(self.ledger, scratch, planned);
        var items: std.ArrayList(budgets.Item) = .empty;
        for (accounts, try realizedOf(self.ledger, scratch, year -| 1)) |id, realized| {
            if (tree.hasChildren(id)) continue;
            for (realized.values, 1..) |value, month| {
                if (value.cents <= 0) continue;
                const amount: Money = .of(@min(value.cents, money.max_leg.cents));
                try items.append(scratch, .{ .account = id, .month = @intCast(month), .amount = amount });
            }
        }
        return .{ .year = year, .items = items.items };
    }

    /// What was realized of Despesas in `year`.
    fn spent(self: PlanningUseCase, scratch: Allocator, year: u16) Allocator.Error!Money {
        for (try realizedOf(self.ledger, scratch, year)) |row| {
            const account = self.ledger.chart.get(row.account);
            if (account.parent == null and account.type == .expense) return row.total;
        }
        return .zero;
    }

    /// What `id` and its subaccounts plan in each month of `year`.
    fn monthsOf(self: PlanningUseCase, year: u16, id: Id) [12]Money {
        var months: [12]Money = @splat(.zero);
        for (self.ledger.budgets.get(year).items) |item| {
            if (self.ledger.chart.within(item.account, id)) months[item.month - 1] = months[item.month - 1].plus(item.amount);
        }
        return months;
    }
};

fn planned(flags: kinds.Flags) bool {
    return flags.evolution;
}

/// What Orçamento of `year` reads of the ledger: the totals of it and of the year before, and no transaction.
pub fn budgetPart(year: u16) @import("application/ports/shared_ledger.zig").Part {
    return .{ .totals = .{ .first = .{ .year = year -| 1, .month = 1 }, .last = .{ .year = year, .month = 12 } }, .budgets = true };
}

// coverage: off
/// What each account (as `evolutions.accountsUnder` orders them) realized in each month of `year`: twelve months are
/// never refused.
fn realizedOf(ledger: *const Ledger, scratch: Allocator, year: u16) Allocator.Error![]const evolutions.Row {
    const spec: evolutions.Spec = .{ .first = .{ .year = year, .month = 1 }, .span = 12, .today = .{ .year = year, .month = 12, .day = 31 } };
    return switch (try evolutions.evolution(ledger, scratch, spec)) {
        .done => |found| found.rows,
        .refused => &.{},
    };
}

/// The figures of a root: Receitas or Despesas.
fn settle(result: *Budget, kind: kinds.Type, months: [12]Money, realized: Money) void {
    const income = kinds.flags(kind).revenue;
    const signed: Money = if (income) realized else Money.zero.minus(realized);
    result.before = result.before.plus(signed);
    for (&result.result, months) |*value, month| value.* = if (income) value.plus(month) else value.minus(month);
    if (income) result.income = result.income.plus(sum(months)) else result.expense = result.expense.plus(sum(months));
}

fn kindOf(tree: anytype, account: anytype) Kind {
    if (!tree.hasChildren(account.id)) return .leaf;
    return if (account.parent == null and account.type == .expense) .title else .group;
}

fn depthOf(tree: anytype, account: anytype) u8 {
    var depth: u8 = 0;
    var each = account;
    while (tree.parentOf(each)) |parent| : (depth +|= 1) each = parent;
    return depth;
}

fn sum(months: [12]Money) Money {
    var total: Money = .zero;
    for (months) |value| total = total.plus(value);
    return total;
}
