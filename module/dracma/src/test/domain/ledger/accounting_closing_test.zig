//! The closed month and the exclusion of an account.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const t = @import("../book.zig");
const Book = t.Book;
const d = t.d;
const in = t.in;
const out = t.out;
const fixture = @import("../fixture.zig");
const bank = fixture.bank_a;
const card = fixture.card;
const market = fixture.market;

const closed = "ledger.closed";

test "refuses to write up to the end of the month closed" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const old = try book.pay(100, d(2026, 10, 15));
    const new = try book.pay(100, d(2026, 11, 2));
    book.ledger.close(.{ .year = 2026, .month = 10 });
    for ([_]u8{ 1, 31 }) |day| {
        try t.expectKey(closed, try book.create(try book.draft(d(2026, 10, day), &.{ out(bank, 1), in(market, 1) })));
    }
    try equal(@as(u32, 10), book.last.?.params[1].code);
    try t.expectDone(try book.create(try book.draft(d(2026, 11, 1), &.{ out(bank, 1), in(market, 1) })));
    try t.expectKey(closed, try book.send(.{ .id = old, .description = "Outra", .legs = book.get(old).legs, .source = book.source() }));
    try t.expectKey(closed, book.delete(old));
    try t.expectDone(try book.send(.{ .id = new, .description = "Outra", .legs = book.get(new).legs, .source = book.source() }));
    try t.expectDone(book.delete(new));
    book.ledger.close(null);
    try t.expectDone(book.delete(old));
}

test "refuses to move the date of a transaction into, or inside, the month closed" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const id = try book.pay(100, d(2026, 11, 2));
    const plan = try book.buy(30000, .{ .total = 3 }, d(2026, 11, 10));
    book.ledger.close(.{ .year = 2026, .month = 10 });
    const legs = book.get(id).legs;
    try t.expectKey(closed, try book.send(.{ .id = id, .description = "Compra", .date = d(2026, 10, 31), .legs = legs, .source = book.source() }));
    try equal(d(2026, 11, 2), book.get(id).date);
    try t.expectDone(try book.send(.{ .id = id, .description = "Compra", .date = d(2026, 11, 1), .legs = legs, .source = book.source() }));
    const parts = book.get(plan).legs;
    // Its installments keep their due dates, all after the month closed.
    try t.expectDone(try book.send(.{ .id = plan, .description = "Compra", .date = d(2026, 10, 10), .legs = parts, .source = book.source() }));
    book.ledger.close(.{ .year = 2026, .month = 11 });
    try t.expectKey(closed, try book.send(.{ .id = plan, .description = "Compra", .date = d(2026, 11, 12), .legs = parts, .source = book.source() }));
}

test "closes only up to a month of the years 1 to 9999" {
    const closing = @import("domain/ledger/closing.zig");
    for ([_]?@import("commons/time.zig").date.YearMonth{ null, .{ .year = 1, .month = 1 }, .{ .year = 9999, .month = 12 } }) |period| {
        try expect(closing.periodRefusal(period) == null);
    }
    for ([_]@import("commons/time.zig").date.YearMonth{ .{ .year = 0, .month = 1 }, .{ .year = 10000, .month = 1 }, .{ .year = 2026, .month = 0 }, .{ .year = 2026, .month = 13 } }) |period| {
        try t.expectKey("ledger.period.range", closing.periodRefusal(period).?.key);
    }
}

/// The legs of the purchase with one change.
fn changed(book: *Book, id: t.Id, at: usize, change: t.Leg) ![]const t.Leg {
    const legs = try book.scratch().dupe(t.Leg, book.get(id).legs);
    legs[at] = change;
    legs[at].id = book.get(id).legs[at].id;
    return legs;
}

test "lets only what is after the month closed change in a purchase in installments" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const id = try book.buy(30000, .{ .total = 3 }, d(2026, 11, 10));
    book.ledger.close(.{ .year = 2026, .month = 11 });
    const legs = book.get(id).legs;
    try t.expectKey(closed, try book.send(.{ .id = id, .description = "Outra", .legs = legs, .source = book.source() }));
    try t.expectKey(closed, try book.send(.{ .id = id, .description = "Compra", .note = "n", .legs = legs, .source = book.source() }));
    try t.expectKey(closed, try book.send(.{ .id = id, .description = "Compra", .realized = false, .legs = legs, .source = book.source() }));
    try t.expectKey(closed, book.delete(id));
    try t.expectKey(closed, try book.resend(id, 1, 100));
    var spec = try book.draft(d(2026, 11, 10), &.{ out(card, 300), in(market, 300) });
    spec.plan = .{ .total = 3 };
    try t.expectKey(closed, try book.create(spec));
    try t.expectDone(try book.update(id, legs));
    try t.expectKey(closed, try book.update(id, &.{ out(card, 60000), in(market, 60000) }));
    var moved = legs[0];
    moved.due = d(2026, 12, 1);
    const pair = try book.scratch().dupe(t.Leg, try changed(&book, id, 0, moved));
    pair[1].due = moved.due;
    try t.expectKey(closed, try book.update(id, pair));
    var mark = legs[0];
    mark.realized = false;
    try t.expectKey(closed, try book.update(id, try changed(&book, id, 0, mark)));
    const early = try book.scratch().dupe(t.Leg, legs);
    early[2].due = d(2026, 11, 25);
    early[3].due = d(2026, 11, 25);
    try t.expectKey(closed, try book.update(id, early));
    const later = try book.scratch().dupe(t.Leg, legs);
    later[2].amount = .of(9000);
    later[3].amount = .of(9000);
    try t.expectDone(try book.update(id, later));
    book.ledger.close(.{ .year = 2026, .month = 12 });
    const unmarked = try book.scratch().dupe(t.Leg, book.get(id).legs);
    unmarked[0].realized = null;
    try t.expectDone(try book.update(id, unmarked));
    book.ledger.close(.{ .year = 2026, .month = 11 });
    try t.expectDone(try book.update(id, &.{ out(card, 29000), in(market, 29000) }));
    const inside = try book.scratch().dupe(t.Leg, legs);
    inside[0].due = d(2026, 11, 12);
    inside[1].due = d(2026, 11, 12);
    try t.expectKey(closed, try book.update(id, inside));
    try t.expectDone(try book.resend(id, 2, 8000));
}

test "shows a purchase without description by its name" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    var spec = try book.draft(d(2026, 11, 10), &.{ out(card, 200), in(market, 200) });
    spec.plan = .{ .total = 2 };
    spec.name = "Loja";
    spec.description = "Loja";
    spec.note = "n";
    try t.expectDone(try book.create(spec));
    book.ledger.close(.{ .year = 2026, .month = 11 });
    const legs = book.get(spec.id).legs;
    try t.expectKey(closed, try book.send(.{ .id = spec.id, .description = null, .legs = legs, .source = book.source() }));
    try t.expectDone(try book.send(.{ .id = spec.id, .description = "Loja", .note = "n", .legs = legs, .source = book.source() }));
    try t.expectDone(try book.send(.{ .id = spec.id, .description = null, .note = "n", .legs = legs, .source = book.source() }));
}

test "refuses a reversal that counts up to the month closed" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const id = try book.buy(20000, .{ .total = 2 }, d(2026, 11, 10));
    book.ledger.close(.{ .year = 2026, .month = 11 });
    try t.expectKey(closed, try book.reverse(id, &.{.{ .installment = 1, .day = d(2026, 11, 20) }}, &.{}));
    try t.expectDone(try book.reverse(id, &.{.{ .installment = 1, .day = d(2026, 12, 20) }}, &.{}));
    book.ledger.close(.{ .year = 2026, .month = 12 });
    try t.expectKey(closed, try book.reverse(id, &.{}, &.{}));
}

fn delete(book: *Book, account: t.Id, rebase: ?t.Id) !?[]const u8 {
    const removal = @import("domain/ledger.zig").chart.removal;
    switch (removal.delete(&book.ledger, .{ .account = account, .rebase = rebase })) {
        .done => |spec| try removal.apply(&book.ledger, book.scratch(), spec),
        .refused => |refused| {
            book.last = refused;
            return refused.key;
        },
    }
    return null;
}

test "excludes an account, moving what its transactions move" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const spec = try book.draft(d(2026, 10, 3), &.{ out(bank, 100), in(fixture.games, 100) });
    try t.expectDone(try book.create(spec));
    const leisure = fixture.leisure;
    try t.expectKey("account.not_found", try delete(&book, fixture.id(999), null));
    try t.expectKey("account.root.not_deletable", try delete(&book, fixture.expense, null));
    try t.expectKey("account.rebase.required", try delete(&book, leisure, null));
    try equal(@as(u32, 1), book.last.?.params[0].plain);
    try t.expectKey("account.not_found", try delete(&book, leisure, fixture.id(999)));
    try t.expectKey("account.rebase.within", try delete(&book, leisure, fixture.games));
    try t.expectKey("account.rebase.within", try delete(&book, leisure, leisure));
    try t.expectKey("account.rebase.not_ledger", try delete(&book, leisure, fixture.housing));
    try t.expectKey("account.rebase.not_ledger", try delete(&book, leisure, fixture.bank_b));
    var rent = book.ledger.chart.get(fixture.rent).*;
    rent.inactive = true;
    try book.ledger.chart.put(rent);
    try t.expectKey("account.rebase.inactive", try delete(&book, leisure, fixture.rent));
    book.ledger.close(.{ .year = 2026, .month = 10 });
    try t.expectKey(closed, try delete(&book, leisure, market));
    book.ledger.close(.{ .year = 2026, .month = 9 });
    try t.expectDone(try delete(&book, leisure, market));
    try expect(book.ledger.chart.find(leisure) == null and book.ledger.chart.find(fixture.games) == null);
    try equal(market, book.get(spec.id).legs[1].account);
    try t.expectDone(try delete(&book, fixture.work, null));
    try t.expectDone(try delete(&book, fixture.housing, fixture.income));
}

fn fails(allocator: std.mem.Allocator) !void {
    var book: Book = try .init(allocator);
    defer book.deinit();
    const spec = try book.draft(d(2026, 10, 3), &.{ out(bank, 100), in(fixture.games, 100) });
    _ = try book.create(spec);
    _ = try book.pay(100, d(2026, 10, 3));
    _ = try delete(&book, fixture.leisure, market);
    book.ledger.close(.{ .year = 2026, .month = 9 });
    _ = try book.update(spec.id, spec.legs);
}

test "survives the lack of memory" {
    try std.testing.checkAllAllocationFailures(gpa, fails, .{});
}

test "what comes from outside may only reverse a purchase of the month closed" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const closing = @import("domain/ledger/closing.zig");
    const id = try book.pay(100, d(2026, 10, 15));
    const untouched = book.get(id);
    try t.expectDone(try book.reverse(id, &.{.{ .installment = 0, .day = d(2026, 11, 5) }}, &.{}));
    const reversed = book.get(id);
    book.ledger.close(.{ .year = 2026, .month = 10 });
    const sent = struct {
        fn key(on: *Book, stored: @TypeOf(untouched), updated: @TypeOf(untouched)) !?[]const u8 {
            return if (try closing.allowSent(&on.ledger, on.scratch(), stored, updated)) |refused| refused.key else null;
        }
    }.key;
    try t.expectDone(try sent(&book, untouched, reversed));
    try t.expectDone(try sent(&book, reversed, untouched));
    var other = reversed;
    other.note = "n";
    try t.expectKey(closed, try sent(&book, untouched, other));
    other = reversed;
    other.name = "Loja";
    try t.expectKey(closed, try sent(&book, untouched, other));
    other = reversed;
    other.installments = 2;
    try t.expectKey(closed, try sent(&book, untouched, other));
    other = reversed;
    const legs = try book.scratch().dupe(t.Leg, reversed.legs);
    legs[0].realized = false;
    other.legs = legs;
    try t.expectKey(closed, try sent(&book, untouched, other));
    // A leg without mark has that of the whole.
    legs[0].realized = null;
    try t.expectDone(try sent(&book, untouched, other));
    legs[0] = reversed.legs[0];
    legs[0].memo = "Fone";
    try t.expectKey(closed, try sent(&book, untouched, other));
    // The purchase sent twice is not the purchase.
    other = untouched;
    other.legs = try std.mem.concat(book.scratch(), t.Leg, &.{ untouched.legs, untouched.legs });
    try t.expectKey(closed, try sent(&book, untouched, other));
    other = reversed;
    other.legs = legs;
    // The account that receives the reversal is one of the purchase.
    legs[0] = reversed.legs[0];
    legs[2].account = fixture.rent;
    var rent = book.ledger.chart.get(fixture.rent).*;
    rent.inactive = true;
    try book.ledger.chart.put(rent);
    try t.expectKey("transaction.account.inactive", try sent(&book, untouched, other));
    // Once its own month is closed the reversal stays too.
    book.ledger.close(.{ .year = 2026, .month = 11 });
    try t.expectKey(closed, try sent(&book, reversed, untouched));
    try t.expectKey(closed, try sent(&book, untouched, reversed));
    try t.expectDone(try sent(&book, reversed, reversed));
}

test "does not exclude an account when a transaction would leave and enter the destination" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const legs = [_]t.Leg{ t.out(fixture.bank_a, 60), t.out(fixture.games, 40), t.in(fixture.market, 100) };
    const spec = try book.draft(t.d(2026, 10, 5), &legs);
    try t.expectDone(try book.create(spec));
    try t.expectKey("account.rebase.repeated", try delete(&book, fixture.games, fixture.market));
    try t.expectDone(try delete(&book, fixture.games, fixture.rent));
    // On the same side of the destination they are two legs of it.
    const shared = try book.draft(t.d(2026, 10, 6), &.{ t.out(fixture.bank_a, 100), t.in(fixture.market, 60), t.in(fixture.leisure, 40) });
    try t.expectDone(try book.create(shared));
    try t.expectDone(try delete(&book, fixture.leisure, fixture.market));
}
