// imports: 15
//! Use cases of the screens of the entries (Extrato and Parcelamentos) as the server computes them: what each screen
//! shows of the ledger comes ready (names, paths, values, totals), so that a client only draws it and none differs from
//! another; and Lançar, what the screen sends turned into the transaction the ledger decides on (`ChangeUseCase`).
//! The results live in `scratch` and borrow from the ledger: valid until it changes.
const std = @import("std");
const Allocator = std.mem.Allocator;

const shared = @import("application/ports/shared_ledger.zig");
const texts = @import("commons/text.zig");
const plans = @import("domain/ledger/installment_plan.zig");
const kinds = @import("domain/ledger/kind.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const statements = @import("domain/ledger/statement.zig");
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const messages = @import("domain/shared/messages.zig");
const Money = @import("domain/shared/money.zig").Money;
const Refusal = @import("domain/shared/refusal.zig").Refusal;

/// The roots, as the screens name them; the accounts of money have no root of their own.
pub const root_names = std.enums.EnumArray(kinds.Type, []const u8).init(.{
    .bank = "",
    .cash = "",
    .credit = "",
    .broker = "",
    .asset = messages.text("report.root.asset"),
    .liability = messages.text("report.root.liability"),
    .equity = messages.text("report.root.equity"),
    .expense = messages.text("report.root.expense"),
    .income = messages.text("report.root.income"),
});

/// The groups of the accounts of the Extrato, in their order.
pub const Group = enum { bank, credit, broker };

/// An account to check in the Extrato; `checked` when its lines are in the statement shown.
pub const StatementAccount = struct { id: Id, name: []const u8, group: Group, checked: bool };

/// A line of the Extrato: the day of its first leg in the month, the accounts checked it moves, the path of the other
/// side ("Despesas › Moradia › Aluguel"), its name, what it does to the balance, and which installment.
pub const Line = struct {
    transaction: Id,
    day: date.Date,
    accounts: []const u8,
    path: []const u8,
    name: []const u8,
    value: Money,
    /// What the legs of the month move, for a line that changes no balance of the accounts checked.
    gross: Money,
    planned: bool,
    /// Of the installment of the month, and of all; 0 when it is no purchase in installments.
    number: u16 = 0,
    count: u16 = 0,
    /// The name the file of the bank gave it, which the search finds too; empty when typed.
    original: []const u8 = "",
};

/// The accounts with a statement, by group; the figures of those checked (none when none is); the lines counted that
/// have the search.
pub const Statement = struct {
    accounts: []const StatementAccount,
    figures: ?statements.Figures,
    lines: []const Line,
};

/// What the Extrato asks for.
pub const StatementSpec = struct {
    month: date.YearMonth,
    show: statements.Show = .both,
    /// The accounts checked; none for those of their type (the banks).
    checked: ?[]const Id = null,
    search: []const u8 = "",
};

/// A purchase in installments seen from the month: the installment that counts in it (its value and the day it is due),
/// how far it went (hundredths of a percent), what the purchase cost, what is left and its months.
pub const Purchase = struct {
    transaction: Id,
    name: []const u8,
    card: []const u8,
    number: u16,
    count: u16,
    progress: u32,
    value: Money,
    total: Money,
    remaining: Money,
    first: date.YearMonth,
    last: date.YearMonth,
    due: date.Date,
};

/// What a card takes in the month: its installments, how many end in it, and the last day one is due.
pub const CardTotal = struct { card: []const u8, total: Money, count: u16 = 0, ending: u16 = 0, due: date.Date };
/// A bar of Parcelamentos: what the installments of a month add up to.
pub const MonthTotal = struct { month: date.YearMonth, total: Money };
/// The sums of the purchases shown.
pub const Sums = struct { value: Money = .zero, total: Money = .zero, remaining: Money = .zero };

/// How many months the bars of Parcelamentos show, the month first.
pub const ahead = 9;

/// Parcelamentos of a month. Only `purchases` and `sums` follow the search; the rest counts every purchase.
pub const Installments = struct {
    total: Money,
    remaining: Money,
    /// The purchases that have an installment in the month.
    count: u16,
    /// The month of the last installment left; none when none is left.
    last: ?date.YearMonth,
    cards: []const CardTotal,
    months: [ahead]MonthTotal,
    /// Those that have the search, and their sums.
    purchases: []const Purchase,
    sums: Sums,
};

/// An account to pick, as the lists show it: its name, under its groups by `depth`; one that is not `pickable` only
/// shows where the others are.
pub const Choice = struct { id: Id, name: []const u8, depth: u8, pickable: bool = true };

/// What Lançar sends: a saída leaves `account` for `category`, an entrada comes from `category` into `account`.
pub const Launch = struct {
    id: Id,
    income: bool = false,
    description: []const u8,
    note: []const u8 = "",
    cents: i64,
    day: date.Date,
    /// 1 (or 0) for none.
    installments: u16 = 1,
    realized: bool = true,
    account: ?Id = null,
    category: ?Id = null,
};

/// Reads `ledger` and changes nothing.
pub const EntriesUseCase = struct {
    ledger: *const Ledger,

    /// The name of an account as the screens show it: its root's for a root.
    pub fn name(self: EntriesUseCase, id: Id) []const u8 {
        const account = self.ledger.chart.find(id) orelse return "—";
        return if (account.parent == null) root_names.get(account.type) else account.name;
    }

    /// "Despesas › Moradia › Aluguel": from the root to the account.
    pub fn path(self: EntriesUseCase, scratch: Allocator, id: Id) Allocator.Error![]const u8 {
        const chart = &self.ledger.chart;
        var account = chart.find(id) orelse return "—";
        var names: std.ArrayList([]const u8) = .empty;
        try names.append(scratch, self.name(account.id));
        while (chart.parentOf(account)) |parent| : (account = parent) try names.insert(scratch, 0, self.name(parent.id));
        return std.mem.join(scratch, " › ", names.items);
    }

    /// The accounts with a statement and in use, in the tree's order, each checked as `checked` says (or as its type).
    pub fn statementAccounts(self: EntriesUseCase, scratch: Allocator, checked: ?[]const Id) Allocator.Error![]const StatementAccount {
        const chart = &self.ledger.chart;
        var result: std.ArrayList(StatementAccount) = .empty;
        for (try chart.ordered(scratch, try chart.rootIds(scratch))) |id| {
            const account = chart.get(id);
            if (!kinds.flags(account.type).statement or account.inactive) continue;
            const on = if (checked) |given| contains(given, id) else kinds.flags(account.type).default_statement;
            try result.append(scratch, .{ .id = id, .name = self.name(id), .group = groupOf(account.type), .checked = on });
        }
        return result.items;
    }

    /// The Extrato of the month: the figures and lines of the accounts checked, as `spec.show` counts them.
    pub fn statement(self: EntriesUseCase, scratch: Allocator, spec: StatementSpec) Allocator.Error!Statement {
        const accounts = try self.statementAccounts(scratch, spec.checked);
        var scope: std.ArrayList(Id) = .empty;
        for (accounts) |account| {
            if (account.checked) try scope.append(scratch, account.id);
        }
        const found = switch (try statements.scoped(self.ledger, scratch, scope.items, spec.month)) {
            .done => |value| value,
            .refused => return .{ .accounts = accounts, .figures = null, .lines = &.{} },
        };
        const search = try texts.normalize(scratch, spec.search);
        var lines: std.ArrayList(Line) = .empty;
        for (found.lines) |line| {
            if (!spec.show.counts(line)) continue;
            if (!try has(scratch, line.tx.shown(), search) and !try has(scratch, line.tx.name orelse "", search)) continue;
            try lines.append(scratch, try self.lineOf(scratch, &found, line));
        }
        return .{ .accounts = accounts, .figures = found.figures(self.ledger, spec.show), .lines = lines.items };
    }

    fn lineOf(self: EntriesUseCase, scratch: Allocator, found: *const statements.Statement, line: statements.Line) Allocator.Error!Line {
        const tx = line.tx;
        const touched = try found.touched(self.ledger, scratch, line);
        const names = try scratch.alloc([]const u8, touched.len);
        for (touched, names) |id, *each| each.* = self.name(id);
        const others = try found.counterparts(self.ledger, scratch, line);
        return .{
            .transaction = tx.id,
            .day = tx.effective(line.legs[0]),
            .accounts = try std.mem.join(scratch, ", ", names),
            .path = try self.path(scratch, if (others.len > 0) others[0] else found.account),
            .name = tx.shown(),
            .value = found.value(self.ledger, line),
            .gross = grossOf(line),
            .planned = !line.realized(),
            .number = if (tx.installed()) line.legs[0].number() else 0,
            .count = if (tx.installed()) tx.installments else 0,
            .original = tx.name orelse "",
        };
    }

    /// Parcelamentos of the month: its totals, what each card takes, the months ahead and the purchases.
    pub fn installments(self: EntriesUseCase, scratch: Allocator, month: date.YearMonth, search: []const u8) Allocator.Error!Installments {
        const found = try plans.of(self.ledger, scratch, month);
        var cards: std.AutoArrayHashMapUnmanaged(Id, CardTotal) = .empty;
        var purchases: std.ArrayList(Purchase) = .empty;
        var sums: Sums = .{};
        var last: i32 = std.math.minInt(i32);
        const wanted = try texts.normalize(scratch, search);
        for (found.plans) |plan| {
            const purchase = self.purchaseOf(plan);
            last = @max(last, lastLeft(plan, month));
            const entry = try cards.getOrPutValue(scratch, cardOf(plan), .{ .card = purchase.card, .total = .zero, .due = purchase.due });
            entry.value_ptr.total = entry.value_ptr.total.plus(plan.amount);
            entry.value_ptr.count += 1;
            if (plan.last()) entry.value_ptr.ending += 1;
            entry.value_ptr.due = date.fromSerial(@max(date.serial(purchase.due), date.serial(entry.value_ptr.due)));
            if (!try has(scratch, plan.transaction.shown(), wanted)) continue;
            try purchases.append(scratch, purchase);
            sums.value = sums.value.plus(purchase.value);
            sums.total = sums.total.plus(purchase.total);
            sums.remaining = sums.remaining.plus(purchase.remaining);
        }
        var months: [ahead]MonthTotal = undefined;
        for (&months, 0..) |*slot, index| {
            const each = date.plus(month, @intCast(index));
            slot.* = .{ .month = each, .total = if (index == 0) found.total else try self.installedIn(scratch, each) };
        }
        return .{
            .total = found.total,
            .remaining = found.remaining,
            .count = @intCast(found.plans.len),
            .last = if (last == std.math.minInt(i32)) null else monthOf(last),
            .cards = cards.values(),
            .months = months,
            .purchases = purchases.items,
            .sums = sums,
        };
    }

    /// What the installments of a month ahead add up to.
    fn installedIn(self: EntriesUseCase, scratch: Allocator, month: date.YearMonth) Allocator.Error!Money {
        if (self.ledger.totals) |totals| return plans.totalOf(totals, month);
        return (try plans.of(self.ledger, scratch, month)).total;
    }

    fn purchaseOf(self: EntriesUseCase, plan: plans.Plan) Purchase {
        const tx = plan.transaction;
        var first: i32 = std.math.maxInt(i32);
        var last: i32 = std.math.minInt(i32);
        var due = tx.date;
        for (tx.legs) |leg| {
            if (leg.kind != .purchase or leg.direction != .incoming) continue;
            const day = tx.effective(leg);
            first = @min(first, monthIndex(date.monthOf(day)));
            last = @max(last, monthIndex(date.monthOf(day)));
            if (leg.number() == plan.number) due = day;
        }
        return .{
            .transaction = tx.id,
            .name = tx.shown(),
            .card = self.name(cardOf(plan)),
            .number = plan.number,
            .count = tx.installments,
            .progress = @intCast(Money.of(plan.number).shareOf(.of(@max(tx.installments, 1)))),
            .value = plan.amount,
            .total = tx.amount(),
            .remaining = plan.after,
            .first = monthOf(first),
            .last = monthOf(last),
            .due = due,
        };
    }

    /// Every account, in the tree's order, the roots included; only those of the third level may be picked.
    pub fn choices(self: EntriesUseCase, scratch: Allocator) Allocator.Error![]const Choice {
        const chart = &self.ledger.chart;
        const all = try chart.ordered(scratch, try chart.rootIds(scratch));
        const result = try scratch.alloc(Choice, all.len);
        for (result, all) |*slot, id| {
            var account = chart.get(id);
            var depth: u8 = 0;
            while (chart.parentOf(account)) |parent| : (depth +|= 1) account = parent;
            slot.* = .{ .id = id, .name = self.name(id), .depth = depth, .pickable = chart.pickable(chart.get(id)) };
        }
        return result;
    }
};

/// The transaction Lançar asks for: the value leaves one side for the other, in installments when more than one.
/// What the Extrato of `month` reads of the ledger: the balances before it in the totals, and the transactions of it.
pub fn statementPart(month: date.YearMonth) shared.Part {
    const only: shared.Months = .{ .first = month, .last = month };
    return .{ .totals = only, .listed = .{ .days = only.days() } };
}

/// What Parcelamentos of `month` reads of the ledger.
pub fn installmentsPart(month: date.YearMonth) shared.Part {
    const month_only: shared.Months = .{ .first = month, .last = month };
    return .{ .totals = .{ .first = month, .last = date.plus(month, ahead - 1) }, .listed = .{ .installments = month_only.days() } };
}

/// The transaction Lançar asks for: the value leaves one side for the other, in installments when more than one.
/// Refused when a side is missing; the ledger decides the rest.
pub fn launched(launch: Launch, legs: *[2]@import("domain/ledger/transaction.zig").Leg, source: ids.Source) LaunchOutcome {
    const creation = @import("domain/ledger/create.zig");
    const account = launch.account orelse return .{ .refused = sides };
    const category = launch.category orelse return .{ .refused = sides };
    const amount: Money = .of(@intCast(@min(@abs(launch.cents), @as(u64, std.math.maxInt(i64)))));
    const from, const to = if (launch.income) .{ category, account } else .{ account, category };
    legs.* = .{
        .{ .id = source.next(), .account = from, .direction = .outgoing, .amount = amount },
        .{ .id = source.next(), .account = to, .direction = .incoming, .amount = amount },
    };
    return .{ .done = creation.CreateSpec{
        .id = launch.id,
        .description = launch.description,
        .note = launch.note,
        .date = launch.day,
        .realized = launch.realized,
        .plan = if (launch.installments > 1) .{ .total = launch.installments } else null,
        .legs = legs,
        .source = source,
    } };
}

pub const LaunchOutcome = @import("domain/shared/refusal.zig").Outcome(@import("domain/ledger/create.zig").CreateSpec);

/// Why `launched` refuses: the account or the category was not picked.
const sides = Refusal.validation("entry.sides.required");

/// Months since the year 0, to compare months.
fn monthIndex(month: date.YearMonth) i32 {
    return @as(i32, month.year) * 12 + month.month - 1;
}

fn monthOf(index: i32) date.YearMonth {
    return .{ .year = @intCast(@divFloor(index, 12)), .month = @intCast(@mod(index, 12) + 1) };
}

/// The month of the last installment of the purchase still to pay after `month`; the least when none is.
fn lastLeft(plan: plans.Plan, month: date.YearMonth) i32 {
    var last: i32 = std.math.minInt(i32);
    for (plan.transaction.legs) |leg| {
        if (leg.kind != .purchase or leg.direction != .incoming or plan.transaction.reversed(leg.number())) continue;
        const at = monthIndex(date.monthOf(plan.transaction.effective(leg)));
        if (at > monthIndex(month)) last = @max(last, at);
    }
    return last;
}

/// What the purchase legs of the line take in.
fn grossOf(line: statements.Line) Money {
    var total: Money = .zero;
    for (line.legs) |leg| {
        if (leg.kind == .purchase and leg.direction == .incoming) total = total.plus(leg.amount);
    }
    return total;
}

fn groupOf(t: kinds.Type) Group {
    return switch (t) {
        .credit => .credit,
        .broker => .broker,
        else => .bank,
    };
}

fn contains(list: []const Id, id: Id) bool {
    for (list) |each| {
        if (ids.eql(each, id)) return true;
    }
    return false;
}

/// Whether `text` has `wanted` (already normalized), without accents and in any case.
fn has(scratch: Allocator, text: []const u8, wanted: []const u8) Allocator.Error!bool {
    if (wanted.len == 0) return true;
    return std.mem.indexOf(u8, try texts.normalize(scratch, text), wanted) != null;
}

/// The account the installment leaves: the card.
fn cardOf(plan: plans.Plan) Id {
    for (plan.transaction.legs) |leg| {
        if (leg.kind == .purchase and leg.direction == .outgoing and leg.number() == plan.number) return leg.account;
    }
    return @splat(0);
}
