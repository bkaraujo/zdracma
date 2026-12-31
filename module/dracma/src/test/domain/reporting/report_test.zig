const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const book = @import("../book.zig");
const Book = book.Book;
const d = book.d;
const in = book.in;
const out = book.out;
const fixture = @import("../fixture.zig");
const net_worth = @import("domain/reporting/net_worth.zig");
const Money = @import("domain/shared.zig").money.Money;

fn move(b: *Book, from: book.Id, to: book.Id, amount: i64, day: @import("domain/shared.zig").date.Date, realized: bool) !void {
    var spec = try b.draft(day, &.{ out(from, amount), in(to, amount) });
    spec.realized = realized;
    try book.expectDone(try b.create(spec));
}

fn expectCents(expected: []const i64, found: []const Money) !void {
    try equal(expected.len, found.len);
    for (expected, found) |cents, value| try equal(cents, value.cents);
}

fn rowOf(rows: anytype, account: book.Id) @TypeOf(rows[0]) {
    for (rows) |row| {
        if (std.mem.eql(u8, &row.account, &account)) return row;
    }
    unreachable;
}

test "shows income and expense by month" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const a = b.scratch();

    const evolution = @import("domain/reporting/evolution.zig");
    const spec: evolution.Spec = .{ .first = .{ .year = 2027, .month = 1 }, .span = 3, .today = d(2027, 2, 10) };
    const none = try evolution.evolution(&b.ledger, a, .{ .first = spec.first, .span = 0, .today = spec.today });
    try std.testing.expectEqualStrings("report.span.positive", none.refused.key);
    try move(&b, fixture.salary, fixture.bank_a, 100000, d(2027, 1, 5), true);
    try move(&b, fixture.bank_a, fixture.market, 100, d(2027, 1, 6), true);
    try move(&b, fixture.bank_a, fixture.rent, 1, d(2027, 3, 6), true);
    try move(&b, fixture.bank_a, fixture.market, 1000, d(2027, 2, 6), false);
    const result = (try evolution.evolution(&b.ledger, a, spec)).done;
    try equal(@as(u16, 2), result.elapsed);
    const spent = rowOf(result.rows, fixture.expense);
    try expectCents(&.{ 100, 0, 1 }, spent.values);
    try equal(@as(i64, 101), spent.total.cents);
    try equal(@as(i64, 50), spent.average.cents);
    try expectCents(&.{ 100000, 0, 0 }, result.revenue);
    var planned = spec;
    planned.planned = true;
    const all = (try evolution.evolution(&b.ledger, a, planned)).done;
    try equal(@as(i64, 1000), rowOf(all.rows, fixture.market).values[1].cents);
    const range: @import("domain/ledger/period.zig").Range = .{ .first = d(2027, 1, 1), .last = d(2027, 2, 28) };

    const sums = @import("domain/reporting/sums.zig");
    try equal(@as(usize, 1), (try sums.entries(&b.ledger, a, .{ .account = fixture.market, .range = range })).len);
    const both = try sums.entries(&b.ledger, a, .{ .account = fixture.market, .range = range, .planned = true });
    try equal(@as(usize, 2), both.len);
    try equal(@as(i64, 1000), both[0].value.cents);
    try std.testing.expectEqualSlices(u16, &.{2027}, try evolution.years(&b.ledger, a, false));
}

test "adds up the history in assets, debts and worth" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const a = b.scratch();
    try move(&b, fixture.salary, fixture.bank_a, 100000, d(2025, 11, 5), true);
    var bought = try b.draft(d(2026, 1, 10), &.{ out(fixture.card, 30000), in(fixture.market, 30000) });
    bought.plan = .{ .total = 3 };
    try book.expectDone(try b.create(bought));
    try move(&b, fixture.salary, fixture.bank_a, 50000, d(2026, 1, 15), false);
    try move(&b, fixture.bank_a, fixture.card, 10000, d(2026, 2, 5), true);
    try move(&b, fixture.salary, fixture.bank_a, 90000, d(2027, 5, 5), true);
    const first: @import("domain/shared.zig").date.YearMonth = .{ .year = 2026, .month = 1 };
    try expect((try net_worth.netWorth(&b.ledger, a, first, 0)) == .refused);
    const result = (try net_worth.netWorth(&b.ledger, a, first, 2)).done;
    const bank = rowOf(result.rows, fixture.bank_a);
    try equal(@as(i64, 100000), bank.months[0].balance.cents);
    try equal(@as(i64, 90000), bank.months[1].balance.cents);
    try equal(@as(i64, -10000), bank.variation.cents);
    const cards = rowOf(result.rows, fixture.cards);
    try expect(cards.liability);
    try equal(net_worth.Month{ .previous = .of(10000), .raised = .of(10000), .amortized = .of(10000), .balance = .of(10000) }, cards.months[1]);
    try equal(@as(i64, 100000), result.previous.cents);
    try expectCents(&.{ 90000, 80000 }, result.worth);
    try std.testing.expectEqualSlices(u16, &.{ 2025, 2026, 2027 }, try net_worth.years(&b.ledger, a));
}

test "what an account held as a month begins is in the last total before it, in whatever order they come" {
    const periods = @import("domain/ledger/period.zig");
    const MonthTotal = @import("domain/ledger/ledger.zig").MonthTotal;
    const bank = fixture.bank_a;
    const totals = [_]MonthTotal{
        .{ .account = bank, .month = .{ .year = 2026, .month = 5 }, .balance = .of(50), .balance_planned = .of(70) },
        .{ .account = bank, .month = .{ .year = 2026, .month = 2 }, .balance = .of(20), .balance_planned = .of(20) },
        .{ .account = fixture.card, .month = .{ .year = 2026, .month = 6 }, .balance = .of(1), .balance_planned = .of(1) },
        .{ .account = bank, .month = .{ .year = 2026, .month = 6 }, .balance = .of(60), .balance_planned = .of(60) },
    };
    try equal(periods.Balances{ .realized = .of(50), .planned = .of(20) }, periods.heldBefore(&totals, bank, .{ .year = 2026, .month = 6 }));
    try equal(periods.Balances{ .realized = .of(60) }, periods.heldBefore(&totals, bank, .{ .year = 2027, .month = 1 }));
    try equal(periods.Balances{}, periods.heldBefore(&totals, bank, .{ .year = 2026, .month = 2 }));
}

test "what the accounts held before a day is the same from the totals and from every leg" {
    const parts = @import("../../infrastructure/http/memory_parts.zig");
    const periods = @import("domain/ledger/period.zig");
    var b: Book = try .init(gpa);
    defer b.deinit();
    const a = b.scratch();
    try move(&b, fixture.salary, fixture.bank_a, 100000, d(2026, 11, 5), true);
    try move(&b, fixture.bank_a, fixture.market, 700, d(2026, 12, 3), true);
    try move(&b, fixture.bank_b, fixture.market, 50, d(2026, 12, 9), false);
    try move(&b, fixture.bank_a, fixture.card, 9000, d(2026, 12, 20), true);
    const totals = try parts.totalsOf(&b.ledger, a);
    const days = [_]@import("domain/shared.zig").date.Date{ d(2026, 11, 1), d(2026, 12, 1), d(2026, 12, 10), d(2027, 1, 1) };
    for ([_]book.Id{ fixture.banks, fixture.salary, fixture.card, fixture.expense }) |account| {
        const members = try periods.membersOf(a, &b.ledger.chart, &.{account});
        for (days) |day| {
            b.ledger.totals = null;
            const expected = periods.openingOf(&b.ledger, &members, day);
            b.ledger.totals = totals;
            try equal(expected, periods.openingOf(&b.ledger, &members, day));
        }
    }
}

test "a month with nothing but planned legs is no flow until the planned count" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const month: @import("domain/shared.zig").date.YearMonth = .{ .year = 2027, .month = 1 };
    b.ledger.totals = &.{.{ .account = fixture.market, .month = month, .planned_incoming = .of(5) }};

    const sums = @import("domain/reporting/sums.zig");
    try equal(@as(usize, 0), (try sums.flows(&b.ledger, b.scratch(), false)).count());
    const planned = try sums.flows(&b.ledger, b.scratch(), true);
    try equal(@as(i64, 5), planned.get(.{ .account = fixture.market, .month = month }).?.incoming.cents);
}

test "lists the realized transactions of an account in a period" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const a = b.scratch();
    var split = try b.draft(d(2027, 1, 5), &.{ out(fixture.bank_a, 100), in(fixture.market, 60), in(fixture.rent, 30), in(fixture.market, 10) });
    split.description = "Dividida";
    try book.expectDone(try b.create(split));
    try move(&b, fixture.bank_a, fixture.rent, 7, d(2027, 1, 6), false);
    const range: @import("domain/ledger/period.zig").Range = .{ .first = d(2027, 1, 1), .last = d(2027, 1, 31) };
    const found = try net_worth.lines(&b.ledger, a, .{ .account = fixture.banks, .range = range });
    try equal(@as(usize, 1), found.len);
    try equal(@as(i64, -100), found[0].value.cents);
    try equal(@as(usize, 2), found[0].counterparts.len);
    try equal(fixture.market, found[0].counterparts[0]);
    try equal(fixture.rent, found[0].counterparts[1]);
}

test "adds up the money that came into and went out of the accounts of money, month by month" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const a = b.scratch();
    try move(&b, fixture.salary, fixture.bank_a, 500000, d(2027, 1, 5), true);
    try move(&b, fixture.bank_a, fixture.market, 20000, d(2027, 1, 5), true);
    try move(&b, fixture.bank_a, fixture.bank_b, 70000, d(2027, 2, 1), true);
    try move(&b, fixture.card, fixture.games, 9000, d(2027, 2, 3), true);
    try move(&b, fixture.bank_b, fixture.card, 9000, d(2027, 3, 10), true);
    try move(&b, fixture.bank_a, fixture.rent, 100000, d(2027, 3, 12), false);
    try move(&b, fixture.salary, fixture.bank_a, 1, d(2026, 12, 31), true);
    try move(&b, fixture.salary, fixture.bank_a, 1, d(2027, 4, 1), true);
    const split = try b.draft(d(2027, 2, 20), &.{ out(fixture.bank_a, 600), out(fixture.bank_a, 400), in(fixture.market, 1000) });
    try book.expectDone(try b.create(split));
    var plan = try b.draft(d(2027, 2, 25), &.{ out(fixture.bank_b, 2000), in(fixture.leisure, 2000) });
    plan.plan = .{ .total = 2 };
    try book.expectDone(try b.create(plan));

    const cash_flow = @import("domain/reporting/cash_flow.zig");
    const result = try cash_flow.cashFlow(&b.ledger, a, .{ .last = .{ .year = 2027, .month = 3 }, .span = 3 });
    try equal(@as(usize, 3), result.months.len);
    try equal(@as(u8, 1), result.months[0].month);
    try equal(cash_flow.CashFlow, @TypeOf(result));
    try equal(@as(i64, 500000), result.flows[0].incoming.cents);
    try equal(@as(i64, 20000), result.flows[0].outgoing.cents);
    try equal(@as(i64, 0), result.flows[1].incoming.cents);
    try equal(@as(i64, 2000), result.flows[1].outgoing.cents);
    try equal(@as(i64, 10000), result.flows[2].outgoing.cents);
    try equal(@as(i64, 500000), result.total.incoming.cents);
    try equal(@as(i64, 32000), result.total.outgoing.cents);
    try expect(cash_flow.isMoney(&b.ledger, fixture.bank_b));
    try expect(!cash_flow.isMoney(&b.ledger, fixture.card));
}
