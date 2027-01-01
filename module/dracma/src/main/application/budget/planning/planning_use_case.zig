//! The functions of `budget/planning`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("application/budget/planning/types.zig");
const Budget = types.Budget;
const Cell = types.Cell;
const Kind = types.Kind;
const PlanningUseCase = types.PlanningUseCase;
const Row = types.Row;
const ledgers = @import("domain/ledger.zig");
const Ledger = ledgers.Ledger;
const budgets = @import("domain/ledger.zig").budgets;
const kinds = @import("domain/ledger.zig").kind;
const evolutions = @import("domain/reporting.zig").evolution;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;
const Money = money.Money;
const refusals = @import("domain/shared.zig").refusal;
const Refusal = refusals.Refusal;

pub fn budget(self: PlanningUseCase, scratch: Allocator, year: u16, search: []const u8) Allocator.Error!Budget {
    const tree = &self.ledger.chart;
    const accounts = try evolutions.accountsUnder(self.ledger, scratch, planned);
    const before = try realizedOf(self.ledger, scratch, year -| 1);

    const records = @import("application/records.zig");
    const records_case: records.RecordsUseCase = .{ .ledger = self.ledger };

    const entries = @import("application/entries.zig");
    const names: entries.EntriesUseCase = .{ .ledger = self.ledger };
    const shown = try records_case.shownOf(scratch, accounts, search);
    var rows: std.ArrayList(Row) = .empty;
    var result: Budget = .{
        .year = year, .rows = &.{}, .result = @splat(.zero), .total = .zero, .before = .zero, .income = .zero, .income_average = .zero,
        .expense = .zero, .expense_average = .zero, .percent = 0,
    };
    for (accounts, before) |id, realized| {
        const account = tree.get(id);
        const months = monthsOf(self, year, id);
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
    result.realized = try spent(self, scratch, year);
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

fn planned(flags: kinds.Flags) bool {
    return flags.evolution;
}

/// What Orçamento of `year` reads of the ledger: the totals of it and of the year before, and no transaction.
pub fn budgetPart(year: u16) @import("application/ledger.zig").Part {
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
