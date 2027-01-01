//! The functions of `entries/use_case`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("application/entries/use_case/types.zig");
const CardTotal = types.CardTotal;
const Choice = types.Choice;
const EntriesUseCase = types.EntriesUseCase;
const Group = types.Group;
const Installments = types.Installments;
const Launch = types.Launch;
const LaunchOutcome = types.LaunchOutcome;
const Line = types.Line;
const MonthTotal = types.MonthTotal;
const Purchase = types.Purchase;
const Statement = types.Statement;
const StatementAccount = types.StatementAccount;
const StatementSpec = types.StatementSpec;
const Sums = types.Sums;
const ahead = types.ahead;
const shared = @import("application/ledger.zig");
const texts = @import("commons/text.zig");
const date = @import("commons/time.zig").date;
const kinds = @import("domain/ledger.zig").kind;
const plans = @import("domain/ledger.zig").installment.plan;
const statements = @import("domain/ledger.zig").statement;
const Money = @import("domain/shared.zig").money.Money;
const Refusal = @import("domain/shared.zig").refusal.Refusal;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const messages = @import("domain/shared.zig").messages;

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
        try lines.append(scratch, try lineOf(self, scratch, &found, line));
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
        const purchase = purchaseOf(self, plan);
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
        slot.* = .{ .month = each, .total = if (index == 0) found.total else try installedIn(self, scratch, each) };
    }
    return .{
        .total = found.total,
        .remaining = found.remaining,
        .count = @intCast(found.plans.len),
        .last = if (last == std.math.minInt(i32)) null else date.fromMonthSerial(last),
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
        first = @min(first, date.monthSerial(date.monthOf(day)));
        last = @max(last, date.monthSerial(date.monthOf(day)));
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
        .first = date.fromMonthSerial(first),
        .last = date.fromMonthSerial(last),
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

/// What the Extrato of `month` reads of the ledger: the balances before it in the totals, and the transactions of it.
pub fn statementPart(month: date.YearMonth) shared.Part {
    const only: date.Months = .{ .first = month, .last = month };
    return .{ .totals = only, .listed = .{ .days = only.days() } };
}

/// What Parcelamentos of `month` reads of the ledger.
pub fn installmentsPart(month: date.YearMonth) shared.Part {
    const month_only: date.Months = .{ .first = month, .last = month };
    return .{ .totals = .{ .first = month, .last = date.plus(month, ahead - 1) }, .listed = .{ .installments = month_only.days() } };
}

/// The transaction Lançar asks for: the value leaves one side for the other, in installments when more than one.
/// Refused when a side is missing; the ledger decides the rest.
pub fn launched(launch: Launch, legs: *[2]@import("domain/ledger.zig").transaction.Leg, source: ids.Source) LaunchOutcome {
    const creation = @import("domain/ledger.zig").transaction.creation;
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

/// Why `launched` refuses: the account or the category was not picked.
const sides = Refusal.validation("entry.sides.required");

/// The month of the last installment of the purchase still to pay after `month`; the least when none is.
fn lastLeft(plan: plans.Plan, month: date.YearMonth) i32 {
    var last: i32 = std.math.minInt(i32);
    for (plan.transaction.legs) |leg| {
        if (leg.kind != .purchase or leg.direction != .incoming or plan.transaction.reversed(leg.number())) continue;
        const at = date.monthSerial(date.monthOf(plan.transaction.effective(leg)));
        if (at > date.monthSerial(month)) last = @max(last, at);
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
