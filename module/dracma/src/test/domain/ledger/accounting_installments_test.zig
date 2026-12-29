//! Purchases in installments: the plan, the edition and sending one installment again.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const t = @import("../book.zig");
const Book = t.Book;
const d = t.d;
const in = t.in;
const n = t.numbered;
const out = t.out;
const fixture = @import("../fixture.zig");
const bank = fixture.bank_a;
const card = fixture.card;
const market = fixture.market;

const day = d(2026, 11, 10);
const splits = "transaction.installments.splits";

/// The amounts that come in, installment by installment.
fn expectAmounts(book: *Book, id: t.Id, expected: []const i64) !void {
    var found: std.ArrayList(i64) = .empty;
    for (book.get(id).legs) |leg| {
        if (leg.direction == .incoming and leg.kind == .purchase) try found.append(book.scratch(), leg.amount.cents);
    }
    try std.testing.expectEqualSlices(i64, expected, found.items);
}

test "writes a pair of legs for each installment" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const id = try book.buy(30000, .{ .total = 3 }, day);
    const stored = book.get(id);
    try equal(@as(usize, 6), stored.legs.len);
    try equal(@as(u16, 3), stored.installments);
    try equal(@as(i64, 30000), stored.amount().cents);
    for (stored.legs, 0..) |leg, i| {
        try equal(t.d(2026, if (i < 2) 11 else if (i < 4) 12 else 1, 10).month, stored.effective(leg).month);
    }
    const uneven = try book.buy(10000, .{ .total = 3 }, day);
    try expectAmounts(&book, uneven, &.{ 3334, 3333, 3333 });

    const installments = @import("domain/ledger/installments.zig");
    const seen = try book.buy(96000, .{ .total = 10, .first = 3 }, installments.postedOn(d(2026, 11, 8), 3));
    const partial = book.get(seen);
    try equal(d(2026, 9, 8), partial.date);
    try equal(@as(usize, 16), partial.legs.len);
    try equal(d(2026, 11, 8), partial.effective(partial.legs[0]));
    try equal(d(2027, 6, 8), partial.effective(partial.legs[15]));
    try equal(d(2027, 1, 10), installments.due(day, 3));
}

test "refuses a plan that doesn't fit" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    var spec = try book.draft(day, &.{ in(market, 1000), out(card, 1000) });
    spec.plan = .{ .total = 1 };
    try t.expectKey("transaction.installments.range", try book.create(spec));
    spec.plan = .{ .total = 1000 };
    try t.expectKey("transaction.installments.range", try book.create(spec));
    spec.plan = .{ .total = 3, .first = 4 };
    try t.expectKey("transaction.installments.first", try book.create(spec));
    spec.plan = .{ .total = 3, .first = 0 };
    try t.expectKey("transaction.installments.first", try book.create(spec));
    spec.plan = .{ .total = 3 };
    try t.expectDone(try book.create(spec));
    spec.legs = &.{ out(card, 10), in(market, 5), in(fixture.rent, 5) };
    try t.expectKey(splits, try book.create(spec));
    spec.legs = &.{ out(card, 10), out(market, 10) };
    try t.expectKey(splits, try book.create(spec));
    spec.legs = &.{ n(out(card, 10), 1, null), in(market, 10) };
    try t.expectKey(splits, try book.create(spec));
    spec.legs = &.{ out(card, 10), n(in(market, 10), 1, null) };
    try t.expectKey(splits, try book.create(spec));
    spec.legs = &.{ out(card, -10), in(market, -10) };
    try t.expectKey("transaction.split.not_positive", try book.create(spec));
    spec.legs = &.{ out(card, 2), in(market, 2) };
    try t.expectKey("transaction.installments.too_small", try book.create(spec));
}

test "refuses to send again what doesn't fit" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const id = try book.buy(30000, .{ .total = 3 }, day);
    try t.expectKey("transaction.split.not_positive", try book.resend(id, 1, 0));
    try t.expectKey("transaction.split.too_large", try book.resend(id, 1, 1_000_000_000_000));
    try t.expectKey("transaction.installment.not_found", try book.resend(id, 4, 100));
    try t.expectDone(try book.resend(id, 2, 9000));
    try expectAmounts(&book, id, &.{ 10000, 9000, 10000 });
}

test "shares a new total again and keeps the same one as it is" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const id = try book.buy(30000, .{ .total = 3 }, day);
    try t.expectDone(try book.resend(id, 2, 9000));
    try t.expectDone(try book.update(id, &.{ in(market, 29000), out(card, 29000) }));
    try expectAmounts(&book, id, &.{ 10000, 9000, 10000 });
    try t.expectDone(try book.update(id, &.{ out(card, 10000), in(market, 10000) }));
    try expectAmounts(&book, id, &.{ 3334, 3333, 3333 });
    try t.expectKey("transaction.installments.too_small", try book.update(id, &.{ out(card, 2), in(market, 2) }));
}

test "keeps the due day of each installment when rewriting" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const id = try book.buy(30000, .{ .total = 3 }, day);
    const early = d(2026, 11, 25);
    const legs = try book.scratch().dupe(t.Leg, book.get(id).legs);
    legs[2].due = early;
    try t.expectKey(splits, try book.update(id, legs));
    legs[3].due = early;
    try t.expectDone(try book.update(id, legs));
    try equal(early, book.get(id).effective(book.get(id).legs[2]));
    try t.expectDone(try book.update(id, &.{ out(card, 30300), in(market, 30300) }));
    try equal(early, book.get(id).effective(book.get(id).legs[2]));
    try expectAmounts(&book, id, &.{ 10100, 10100, 10100 });
}

test "takes the legs of the whole purchase, one installment at a time" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const id = try book.buy(20000, .{ .total = 2 }, day);
    const one = [_]t.Leg{ n(out(card, 10), 1, null), n(in(market, 10), 1, null) };
    const two = [_]t.Leg{ n(out(card, 10), 2, null), n(in(market, 10), 2, null) };
    try t.expectKey(splits, try book.update(id, &one));
    try t.expectKey(splits, try book.update(id, &.{ out(card, 10), in(market, 5), in(market, 5) }));
    try t.expectKey(splits, try book.update(id, &.{ one[0], n(in(market, 20), 1, null), n(out(card, 20), 2, null), two[1] }));
    try t.expectKey("transaction.installments.accounts", try book.update(id, &(one ++ .{ two[0], n(in(fixture.rent, 10), 2, null) })));
    try t.expectDone(try book.update(id, &(one ++ two)));
    const third = [_]t.Leg{ n(out(card, 10), 3, null), n(in(market, 10), 3, null) };
    try t.expectKey(splits, try book.update(id, &(one ++ two ++ third)));
}

test "adds installments only after the last, in sequence" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    var spec = try book.draft(day, &.{ out(bank, 300), in(market, 300) });
    spec.plan = .{ .total = 3, .first = 2 };
    try t.expectDone(try book.create(spec));
    var legs: std.ArrayList(t.Leg) = .empty;
    try legs.appendSlice(book.scratch(), book.get(spec.id).legs);
    const stored = legs.items.len;
    for ([_]u16{ 1, 5, 1000 }) |number| {
        legs.shrinkRetainingCapacity(stored);
        try legs.appendSlice(book.scratch(), &.{ n(out(bank, 10), number, null), n(in(market, 10), number, null) });
        try t.expectKey(splits, try book.update(spec.id, legs.items));
    }
    legs.shrinkRetainingCapacity(stored);
    for ([_]u16{ 4, 5 }) |number| {
        try legs.appendSlice(book.scratch(), &.{ n(out(fixture.bank_b, 10), number, null), n(in(market, 10), number, null) });
    }
    try t.expectDone(try book.update(spec.id, legs.items));
    try equal(@as(u16, 5), book.get(spec.id).installments);
    try equal(@as(usize, 8), book.get(spec.id).legs.len);
}

test "does not rewrite a purchase stored without numbered legs" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const legs = [_]t.Leg{ out(card, 100), in(market, 100) };
    try book.ledger.transactions.put(.{ .id = fixture.id(500), .date = day, .description = "Antiga", .installments = 2, .legs = &legs });
    try t.expectKey(splits, try book.update(fixture.id(500), &legs));
    const mixed = [_]t.Leg{ out(card, 100), in(market, 100), n(out(card, 100), 2, null), n(in(market, 100), 2, null) };
    try book.ledger.transactions.put(.{ .id = fixture.id(501), .date = day, .description = "Mista", .installments = 2, .legs = &mixed });
    try book.ledger.transactions.put(.{ .id = fixture.id(501), .date = day, .description = "Mista", .installments = 2, .legs = &mixed });
    try t.expectDone(try book.update(fixture.id(501), &.{ n(out(card, 100), 2, null), n(in(market, 100), 2, null) }));
    try t.expectDone(try book.update(fixture.id(501), &.{ out(card, 100), in(market, 100) }));
    const gap = [_]t.Leg{ n(out(card, 100), 1, null), n(out(card, 100), 2, null) };
    try book.ledger.transactions.put(.{ .id = fixture.id(502), .date = day, .description = "Manca", .installments = 2, .legs = &gap });
    try t.expectDone(try book.update(fixture.id(502), &.{ out(card, 0 + 2), in(market, 2) }));
}

fn fails(allocator: std.mem.Allocator) !void {
    var book: Book = try .init(allocator);
    defer book.deinit();
    const id = try book.buy(200, .{ .total = 2 }, day);
    _ = try book.resend(id, 1, 100);
    _ = try book.update(id, &.{ out(card, 200), in(market, 200) });
    _ = try book.update(id, book.get(id).legs);
}

test "survives the lack of memory" {
    try std.testing.checkAllAllocationFailures(gpa, fails, .{});
}

test "an installment split among accounts keeps its whole value, and takes no other one alone" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const legs = [_]t.Leg{
        t.numbered(t.out(card, 100), 1, null), t.numbered(t.in(fixture.market, 60), 1, null), t.numbered(t.in(fixture.games, 40), 1, null),
        t.numbered(t.out(card, 100), 2, null), t.numbered(t.in(fixture.market, 60), 2, null), t.numbered(t.in(fixture.games, 40), 2, null),
    };
    const spec = try book.draft(t.d(2026, 10, 5), &legs);
    try t.expectDone(try book.create(spec));
    try t.expectKey("transaction.installments.splits", try book.resend(spec.id, 2, 90));
    try t.expectDone(try book.update(spec.id, &.{ t.out(card, 200), t.in(fixture.market, 200) }));
    const stored = book.get(spec.id);
    try std.testing.expectEqual(@as(i64, 200), stored.amount().cents);
    for (stored.legs) |leg| try std.testing.expectEqual(@as(i64, 100), leg.amount.cents);
}
