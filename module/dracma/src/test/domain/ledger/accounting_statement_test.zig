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
const installment_plan = @import("domain/ledger/installment_plan.zig");
const periods = @import("domain/ledger/period.zig");
const statements = @import("domain/ledger/statement.zig");
const Statement = statements.Statement;

fn month(b: *Book, account: book.Id, year: u16, m: u8) !Statement {
    return (try statements.month(&b.ledger, b.scratch(), account, .{ .year = year, .month = m })).done;
}

fn closing(b: *Book, account: book.Id, year: u16, m: u8) !i64 {
    return (try month(b, account, year, m)).closing(&b.ledger).cents;
}

/// `amount` from `from` to `to` on `day`, realized or not.
fn move(b: *Book, from: book.Id, to: book.Id, amount: i64, day: @import("domain/shared/date.zig").Date, realized: bool) !void {
    var spec = try b.draft(day, &.{ out(from, amount), in(to, amount) });
    spec.realized = realized;
    try book.expectDone(try b.create(spec));
}

test "answers only for accounts that have a statement" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    for ([_]book.Id{ fixture.banks, fixture.market, fixture.id(999) }) |account| {
        const answer = try statements.month(&b.ledger, b.scratch(), account, .{ .year = 2026, .month = 1 });
        try std.testing.expectEqualStrings("statement.not_allowed", answer.refused.key);
    }
    const whole = try statements.year(&b.ledger, b.scratch(), fixture.banks, 2026);
    try expect(whole == .refused);
}

test "runs a year from January to December" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    try move(&b, fixture.salary, fixture.bank_a, 10000, d(2025, 12, 31), true);
    try move(&b, fixture.bank_a, fixture.market, 1000, d(2026, 1, 1), true);
    try move(&b, fixture.bank_a, fixture.market, 2000, d(2026, 12, 31), true);
    try move(&b, fixture.bank_a, fixture.market, 4000, d(2027, 1, 1), true);
    const year = (try statements.year(&b.ledger, b.scratch(), fixture.bank_a, 2026)).done;
    try equal(d(2026, 1, 1), year.first);
    try equal(d(2026, 12, 31), year.last);
    try equal(@as(i64, 10000), year.opening.cents);
    try equal(@as(usize, 2), year.lines.len);
    try equal(d(2026, 12, 31), year.lines[0].tx.date);
    try equal(@as(i64, 7000), year.closing(&b.ledger).cents);
    try equal(@as(i64, -3000), year.decreases(&b.ledger).cents);
}

test "sums only the realized before and in the month" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    try move(&b, fixture.salary, fixture.bank_a, 100000, d(2027, 1, 5), true);
    try move(&b, fixture.bank_a, fixture.market, 4000, d(2027, 2, 20), false);
    try move(&b, fixture.bank_a, fixture.market, 30000, d(2027, 3, 1), true);
    try move(&b, fixture.bank_a, fixture.rent, 3000, d(2027, 3, 31), false);
    try move(&b, fixture.bank_a, fixture.rent, 5000, d(2027, 4, 1), true);
    const march = try month(&b, fixture.bank_a, 2027, 3);
    try equal(@as(i64, 100000), march.opening.cents);
    try equal(@as(i64, -4000), march.pending.cents);
    try equal(@as(i64, 0), march.increases(&b.ledger).cents);
    try equal(@as(i64, -30000), march.decreases(&b.ledger).cents);
    try equal(@as(i64, 70000), march.closing(&b.ledger).cents);
    try equal(@as(usize, 2), march.lines.len);
    try expect(!march.lines[0].realized() and march.lines[1].realized());
    const others = try march.counterparts(&b.ledger, b.scratch(), march.lines[1]);
    try equal(@as(usize, 1), others.len);
    try equal(fixture.market, others[0]);
    try equal(@as(i64, -500), periods.effect(&b.ledger, fixture.salary, .of(500)).cents);
}

test "lists by day of purchase the installments of each month" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const amazon = try b.buy(90000, .{ .total = 3 }, d(2026, 11, 10));
    try move(&b, fixture.card, fixture.market, 5000, d(2026, 12, 5), true);
    const pharmacy = b.ledger.transactions.all()[1].id;
    const shop = try b.buy(80000, .{ .total = 2 }, d(2026, 12, 20));
    const december = try month(&b, fixture.card, 2026, 12);
    try equal(@as(i64, -30000), december.opening.cents);
    try equal(@as(usize, 3), december.lines.len);
    for (december.lines, [_]book.Id{ shop, pharmacy, amazon }) |line, id| try equal(id, line.tx.id);
    try equal(@as(i64, -30000), december.value(&b.ledger, december.lines[2]).cents);
    try equal(@as(i64, -105000), december.closing(&b.ledger).cents);
    const plans = try installment_plan.of(&b.ledger, b.scratch(), .{ .year = 2026, .month = 12 });
    try equal(@as(usize, 2), plans.plans.len);
    try equal(@as(i64, 70000), plans.total.cents);
    try equal(@as(i64, 70000), plans.remaining.cents);
    const older = plans.plans[1];
    try equal(@as(u16, 2), older.number);
    try expect(!older.first() and !older.last() and plans.plans[0].first() and older.realized());
    try equal(@as(i64, -30000), older.value().cents);
    try equal(fixture.market, (try older.counterparts(b.scratch()))[0]);
    const later = try installment_plan.of(&b.ledger, b.scratch(), .{ .year = 2027, .month = 1 });
    try expect(later.plans[1].last());
}

test "counts a reversal on the day of its credit" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const bought = try b.buy(30000, .{ .total = 3 }, d(2027, 2, 5));
    try book.expectDone(try b.reverse(bought, &.{.{ .installment = 2, .day = d(2027, 2, 5) }}, &.{}));
    var february = try month(&b, fixture.card, 2027, 2);
    try equal(@as(i64, 10000), february.increases(&b.ledger).cents);
    try equal(@as(i64, -10000), february.decreases(&b.ledger).cents);
    const plans = try installment_plan.of(&b.ledger, b.scratch(), .{ .year = 2027, .month = 3 });
    try equal(@as(i64, 0), plans.total.cents);
    try equal(@as(i64, 10000), plans.remaining.cents);
    try equal(@as(i64, 10000), (try installment_plan.of(&b.ledger, b.scratch(), .{ .year = 2027, .month = 2 })).remaining.cents);
    try book.expectDone(try b.reverse(bought, &.{ .{ .installment = 1, .day = d(2027, 3, 10) }, .{ .installment = 2, .day = d(2027, 3, 10) }, .{ .installment = 3, .day = d(2027, 3, 10) } }, &.{}));
    february = try month(&b, fixture.card, 2027, 2);
    try equal(@as(i64, 20000), try closing(&b, fixture.card, 2027, 3) - february.closing(&b.ledger).cents);
    try equal(@as(i64, 0), try closing(&b, fixture.card, 2027, 4));
    try equal(@as(usize, 0), (try installment_plan.of(&b.ledger, b.scratch(), .{ .year = 2030, .month = 1 })).plans.len);
}

test "tells what is planned and leaves out what is of other accounts" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    var bought = try b.draft(d(2027, 1, 5), &.{ out(fixture.card, 200), in(fixture.market, 200) });
    bought.plan = .{ .total = 2 };
    bought.realized = false;
    try book.expectDone(try b.create(bought));
    try move(&b, fixture.bank_a, fixture.market, 10, d(2027, 1, 6), true);
    const january = try month(&b, fixture.card, 2027, 1);
    try equal(@as(usize, 1), january.lines.len);
    const plans = try installment_plan.of(&b.ledger, b.scratch(), .{ .year = 2027, .month = 1 });
    try expect(!plans.plans[0].realized());
    var unmarked = bought;
    unmarked.legs = &.{out(fixture.card, 1)};
    try expect(periods.isRealized(.{ .id = unmarked.id, .date = unmarked.date, .legs = unmarked.legs }, unmarked.legs[0]));
}

test "several accounts at once: a move between two of them nets zero, a parent and its child count each leg once" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    try move(&b, fixture.salary, fixture.bank_a, 10000, d(2026, 11, 30), true);
    try move(&b, fixture.bank_a, fixture.card, 3000, d(2026, 12, 5), true);
    try move(&b, fixture.card, fixture.market, 500, d(2026, 12, 6), false);
    const m: @import("domain/shared/date.zig").YearMonth = .{ .year = 2026, .month = 12 };
    const both = (try statements.scoped(&b.ledger, b.scratch(), &.{ fixture.bank_a, fixture.card }, m)).done;
    try equal(@as(i64, 10000), both.opening.cents);
    try equal(@as(usize, 2), both.lines.len);
    try equal(@as(i64, 0), both.value(&b.ledger, both.lines[1]).cents);
    try equal(@as(usize, 2), (try both.touched(&b.ledger, b.scratch(), both.lines[1])).len);
    try equal(@as(usize, 1), (try both.touched(&b.ledger, b.scratch(), both.lines[0])).len);
    try equal(@as(usize, 0), (try both.counterparts(&b.ledger, b.scratch(), both.lines[1])).len);
    try equal(@as(i64, 10000), both.closing(&b.ledger).cents);
    const planned = both.figures(&b.ledger, .planned);
    try equal(@as(i64, -500), planned.decreases.cents);
    try equal(@as(i64, 0), planned.increases.cents);
    try equal(@as(i64, 9500), both.figures(&b.ledger, .both).closing().cents);
    const nested = (try statements.scoped(&b.ledger, b.scratch(), &.{ fixture.bank_a, fixture.bank_a }, m)).done;
    try equal(@as(i64, 10000), nested.opening.cents);
    try equal(@as(i64, -3000), nested.decreases(&b.ledger).cents);
    try expect(try statements.scoped(&b.ledger, b.scratch(), &.{}, m) == .refused);
    try expect(try statements.scoped(&b.ledger, b.scratch(), &.{ fixture.bank_a, fixture.market }, m) == .refused);
}

test "adds up a split installment, and those paid in the same month" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const first = d(2027, 3, 5);
    const legs = [_]book.Leg{
        book.numbered(out(fixture.bank_a, 100), 1, first),
        book.numbered(in(fixture.market, 60), 1, first),
        book.numbered(in(fixture.rent, 40), 1, first),
        book.numbered(out(fixture.bank_a, 90), 2, d(2027, 4, 5)),
        book.numbered(in(fixture.market, 90), 2, d(2027, 4, 5)),
        book.numbered(out(fixture.bank_a, 80), 3, first),
        book.numbered(in(fixture.market, 80), 3, first),
    };
    const spec = try b.draft(first, &legs);
    try book.expectDone(try b.create(spec));
    const march = try installment_plan.of(&b.ledger, b.scratch(), .{ .year = 2027, .month = 3 });
    try equal(@as(i64, 180), march.total.cents);
    try equal(@as(i64, 90), march.remaining.cents);
    try equal(@as(u16, 3), march.plans[0].number);
    try book.expectDone(try b.reverse(spec.id, &.{.{ .installment = 3, .day = first }}, &.{}));
    try equal(@as(i64, 100), (try installment_plan.of(&b.ledger, b.scratch(), .{ .year = 2027, .month = 3 })).total.cents);
}
