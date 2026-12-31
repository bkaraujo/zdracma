//! Creating, removing and listing transactions.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const strings = std.testing.expectEqualStrings;

const t = @import("../book.zig");
const Book = t.Book;
const d = t.d;
const in = t.in;
const out = t.out;
const fixture = @import("../fixture.zig");
const bank = fixture.bank_a;
const market = fixture.market;
const creation = @import("domain/ledger.zig").transaction.creation;
const queries = @import("domain/ledger.zig").transaction.queries;

const day = d(2026, 11, 10);

test "writes a transaction and removes it once" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    var spec = try book.draft(day, &.{ out(bank, 1000), in(market, 1000) });
    spec.name = "  T1 ";
    spec.note = "   ";
    try t.expectDone(try book.create(spec));
    const stored = book.get(spec.id);
    try strings("T1", stored.name.?);
    try expect(stored.note == null and stored.realized and stored.installments == 1);
    try equal(@as(i64, 1000), stored.amount().cents);
    try equal(day, stored.effective(stored.legs[0]));
    try equal(@as(u64, 1), stored.written);
    try t.expectDone(book.delete(spec.id));
    try t.expectKey("transaction.not_found", book.delete(spec.id));
    try t.expectKey("transaction.not_found", try book.send(.{ .id = spec.id, .description = "x", .legs = spec.legs, .source = book.source() }));
    try t.expectKey("transaction.not_found", try book.resend(spec.id, 1, 100));
    try t.expectKey("transaction.not_found", try book.reverse(spec.id, &.{}, &.{}));
}

test "refuses the texts that don't fit" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const long: []const u8 = &@as([81]u8, @splat('x'));
    const note: []const u8 = &@as([501]u8, @splat('x'));
    var spec = try book.draft(day, &.{ out(bank, 1000), in(market, 1000) });
    spec.description = "   ";
    try t.expectKey("transaction.description.required", try book.create(spec));
    spec.description = long;
    try t.expectKey("transaction.description.too_long", try book.create(spec));
    spec.description = long[0..80];
    spec.name = "  ";
    try t.expectKey("transaction.name.blank", try book.create(spec));
    spec.name = long;
    try t.expectKey("transaction.name.too_long", try book.create(spec));
    spec.name = long[0..80];
    spec.note = note;
    try t.expectKey("transaction.annotation.too_long", try book.create(spec));
    spec.note = note[0..500];
    try t.expectDone(try book.create(spec));
}

fn refused(book: *Book, key: []const u8, legs: []const t.Leg) !void {
    try t.expectKey(key, try book.create(try book.draft(day, legs)));
}

test "refuses an edition without texts or with legs that don't fit" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const unnamed = try book.pay(100, day);
    var named = try book.draft(day, &.{ out(bank, 100), in(market, 100) });
    named.name = "T1";
    try t.expectDone(try book.create(named));
    const legs = named.legs;
    const none: ?[]const u8 = " ";
    try t.expectKey("transaction.name_or_description", try book.send(.{ .id = unnamed, .description = none, .legs = legs, .source = book.source() }));
    try t.expectDone(try book.send(.{ .id = named.id, .description = none, .note = none, .legs = legs, .source = book.source() }));
    try expect(book.get(named.id).description == null and book.get(named.id).note == null);
    try t.expectKey("transaction.not_found", try book.send(.{ .id = fixture.id(999), .description = null, .legs = legs, .source = book.source() }));
    const long: []const u8 = &@as([81]u8, @splat('x'));
    try t.expectKey("transaction.description.too_long", try book.send(.{ .id = unnamed, .description = long, .legs = legs, .source = book.source() }));
    try t.expectKey("transaction.splits.min", try book.send(.{ .id = unnamed, .description = "x", .legs = legs[0..1], .source = book.source() }));
}

test "refuses legs that don't make a transaction" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const max = 999_999_999_999;
    try refused(&book, "transaction.split.not_positive", &.{ out(bank, -10), in(market, 10) });
    try refused(&book, "transaction.split.not_positive", &.{ out(bank, 10), in(market, -10) });
    try refused(&book, "transaction.split.not_positive", &.{ out(bank, max + 1), in(market, 0) });
    try refused(&book, "transaction.split.too_large", &.{ out(bank, max + 1), in(market, max + 1) });
    try refused(&book, "transaction.split.memo_too_short", &.{ out(bank, 10), t.item(in(market, 10), "a") });
    try equal(@as(?u16, 1), book.last.?.leg);
    const long: []const u8 = &@as([81]u8, @splat('x'));
    try refused(&book, "transaction.split.memo_too_long", &.{ out(bank, 10), t.item(in(market, 10), long) });
    try refused(&book, "transaction.splits.min", &.{out(bank, 10)});
    try refused(&book, "transaction.account.repeated", &.{ out(bank, 10), in(bank, 10) });
    try refused(&book, "transaction.balance.involve", &.{ out(fixture.rent, 10), in(market, 10) });
    try refused(&book, "account.not_found", &.{ out(fixture.id(999), 10), in(market, 10) });
    const random: @import("domain/shared.zig").id.Source = .{ .random = std.testing.io };
    try expect(!std.mem.eql(u8, &random.next(), &random.next()));
    try refused(&book, "transaction.balance.sum", &.{ out(bank, 10), in(market, 11) });
    try t.expectDone(try book.create(try book.draft(day, &.{ out(bank, max), in(market, max) })));
    try t.expectDone(try book.create(try book.draft(day, &.{ out(bank, 10), t.item(in(market, 5), "  "), in(market, 5) })));
}

test "takes the legs typed with their numbers" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const n = t.numbered;
    const card = fixture.card;
    const next = d(2026, 12, 10);
    var spec = try book.draft(day, &.{
        n(out(card, 10), 1, null),    n(in(market, 10), 1, null),
        n(out(card, 10), 2, null),    n(in(market, 10), 2, null),
        n(out(card, 10), 3, next),    n(in(market, 10), 3, next),
    });
    try t.expectDone(try book.create(spec));
    try equal(@as(u16, 3), book.get(spec.id).installments);
    try equal(next, book.get(spec.id).effective(book.get(spec.id).legs[2]));
    spec = try book.draft(day, &.{ n(out(card, 10), 1, null), n(in(market, 10), 1, null) });
    try t.expectDone(try book.create(spec));
    try equal(@as(u16, 1), book.get(spec.id).installments);
    const splits = "transaction.installments.splits";
    try refused(&book, splits, &.{ n(out(card, 10), 1, null), n(in(market, 10), 1, null), n(out(card, 10), 3, null), n(in(market, 10), 3, null) });
    try refused(&book, splits, &.{ n(out(card, 10), 2, null), in(market, 10) });
    try refused(&book, splits, &.{ n(out(card, 10), 1, null), n(in(market, 20), 1, null), n(out(card, 10), 2, null) });
    try refused(&book, splits, &.{ n(out(card, 10), 1, null), n(in(market, 10), 1, null), n(out(card, 10), 2, next), n(in(market, 10), 2, null) });
    try refused(&book, "transaction.installments.range", &.{ n(out(card, 10), 1000, null), n(in(market, 10), 1000, null) });
    try refused(&book, "transaction.installments.accounts", &.{
        n(out(card, 10), 1, null), n(in(market, 10), 1, null), n(out(card, 10), 2, null), n(in(fixture.rent, 10), 2, null),
    });
    try refused(&book, "transaction.installments.accounts", &.{
        n(out(card, 20), 1, null), n(in(market, 10), 1, null), n(in(fixture.rent, 10), 1, null), n(out(card, 10), 2, null),
        n(in(market, 10), 2, null),
    });
    try t.expectDone(try book.create(try book.draft(day, &.{
        n(out(bank, 10), 1, null), n(in(market, 10), 1, null), n(out(fixture.bank_b, 10), 2, null), n(in(market, 10), 2, null),
    })));
}

test "takes only the accounts that are not frozen" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const id = try book.pay(1000, day);
    for ([_]t.Id{ fixture.banks, market, fixture.games }) |account| {
        var frozen = book.ledger.chart.get(account).*;
        frozen.inactive = true;
        try book.ledger.chart.put(frozen);
    }
    try refused(&book, "transaction.account.inactive", &.{ out(bank, 10), in(fixture.games, 10) });
    try strings("Banco A", book.last.?.params[0].text);
    try refused(&book, "transaction.account.inactive", &.{ out(fixture.card, 10), in(fixture.games, 10) });
    try strings("Jogos", book.last.?.params[0].text);
    try refused(&book, "transaction.account.inactive", &.{ out(fixture.games, 10), in(bank, 10) });
    try strings("Banco A", book.last.?.params[0].text);
    try t.expectDone(try book.update(id, &.{ out(bank, 2000), in(market, 2000) }));
    try t.expectKey("transaction.account.inactive", try book.update(id, &.{ out(bank, 2000), in(fixture.games, 2000) }));
    try t.expectDone(book.delete(id));
}

test "opens an account on the month of its last leg up to this one" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const today = d(2026, 11, 15);
    try equal(@as(u8, 11), queries.defaultMonth(&book.ledger, fixture.asset, today).month);
    _ = try book.pay(100, d(2027, 1, 1));
    _ = try book.pay(100, d(2026, 8, 3));
    _ = try book.pay(100, d(2026, 5, 3));
    try equal(@as(u8, 8), queries.defaultMonth(&book.ledger, fixture.asset, today).month);
    try equal(@as(u8, 8), queries.defaultMonth(&book.ledger, market, today).month);
    try equal(@as(u8, 11), queries.defaultMonth(&book.ledger, fixture.games, today).month);
    try equal(@as(u32, 3), queries.count(&book.ledger, fixture.asset));
}

test "lists the purchases in installments, the latest first" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const first = try book.buy(100, .{ .total = 2 }, day);
    const later = try book.buy(100, .{ .total = 2 }, d(2026, 12, 1));
    const same = try book.buy(100, .{ .total = 2 }, day);
    _ = try book.pay(100, day);
    const listed = try queries.installed(&book.ledger, book.scratch());
    try equal(@as(usize, 3), listed.len);
    try equal(later, listed[0].id);
    try equal(same, listed[1].id);
    try equal(first, listed[2].id);
}

test "keeps the mark of each leg unless that of the whole changes" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    var planned = try book.draft(day, &.{ out(bank, 1000), in(market, 1000) });
    planned.realized = false;
    try t.expectDone(try book.create(planned));
    var sent: @TypeOf(book.get(planned.id)) = book.get(planned.id);
    try expect(!sent.realized);
    try t.expectDone(try book.update(planned.id, planned.legs));
    try expect(!book.get(planned.id).realized);
    try t.expectDone(try book.send(.{ .id = planned.id, .description = "x", .realized = true, .legs = planned.legs, .source = book.source() }));
    try expect(book.get(planned.id).realized);
    var one = out(bank, 1000);
    one.realized = false;
    try t.expectDone(try book.update(planned.id, &.{ one, in(market, 1000) }));
    try expect(!book.get(planned.id).realized);
    sent = book.get(planned.id);
    try expect(sent.legs[0].realized.? == false and sent.legs[1].realized.?);
}

test "finds the leg a new one replaces by id, then position" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    var legs = [_]t.Leg{ out(bank, 10), in(market, 10) };
    legs[0].realized = false;
    const stored: @import("domain/ledger.zig").transaction.Transaction = .{ .id = fixture.id(1), .date = day, .legs = &legs };
    var updated = stored;
    var moved = [_]t.Leg{ out(fixture.card, 10), in(market, 10), in(market, 10) };
    moved[0].id = fixture.id(5);
    moved[1].id = fixture.id(6);
    updated.legs = &moved;

    const marks = @import("domain/ledger/transaction/marks.zig");
    var resolved = try marks.resolve(book.scratch(), stored, updated);
    try expect(resolved.legs[0].realized.? and resolved.realized);
    updated.installments = 2;
    resolved = try marks.resolve(book.scratch(), stored, updated);
    try expect(!resolved.legs[0].realized.? and !resolved.realized);
}

fn fails(allocator: std.mem.Allocator) !void {
    var book: Book = try .init(allocator);
    defer book.deinit();
    var spec = try book.draft(day, &.{ out(bank, 1000), t.item(in(market, 1000), "Itens") });
    spec.name = "n";
    spec.note = "o";
    _ = try book.create(spec);
    _ = try book.update(spec.id, spec.legs);
    _ = try queries.installed(&book.ledger, book.scratch());
}

test "survives the lack of memory" {
    try std.testing.checkAllAllocationFailures(gpa, fails, .{});
}

test "refuses a day past the year 9999, typed or of an installment" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const range = "transaction.date.range";
    const latest = d(9999, 11, 30);
    var spec = try book.draft(latest, &.{ out(fixture.card, 300), in(fixture.market, 300) });
    spec.plan = .{ .total = 3 };
    try t.expectKey(range, try book.create(spec));
    try t.expectKey(range, try book.create(try book.draft(d(10000, 1, 1), &.{ out(fixture.card, 300), in(fixture.market, 300) })));
    spec.plan = .{ .total = 2 };
    try t.expectDone(try book.create(spec));
    try std.testing.expectEqual(d(9999, 12, 30), book.get(spec.id).legs[2].due.?);
    const legs = book.get(spec.id).legs;
    try t.expectKey(range, try book.send(.{ .id = spec.id, .description = "Compra", .date = d(10000, 1, 1), .legs = legs, .source = book.source() }));
    const late = [_]t.Leg{ legs[0], legs[1], t.numbered(legs[2], 2, d(10000, 1, 1)), t.numbered(legs[3], 2, d(10000, 1, 1)) };
    try t.expectKey(range, try book.update(spec.id, &late));
    try t.expectKey(range, try book.reverse(spec.id, &.{.{ .installment = 2, .day = d(10000, 1, 1) }}, &.{}));
    try t.expectDone(try book.reverse(spec.id, &.{.{ .installment = 2, .day = d(9999, 12, 31) }}, &.{}));
}

test "what is paid at once takes no installment when edited" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const id = try book.pay(100, t.d(2026, 10, 5));
    const legs = [_]t.Leg{ t.numbered(t.out(fixture.bank_a, 100), 5, null), t.numbered(t.in(fixture.market, 100), 5, null) };
    try t.expectKey("transaction.installments.splits", try book.update(id, &legs));
    const first = try book.draft(t.d(2026, 10, 5), &.{ t.numbered(t.out(fixture.bank_a, 9), 1, null), t.numbered(t.in(fixture.market, 9), 1, null) });
    try t.expectDone(try book.create(first));
    try t.expectDone(try book.update(first.id, first.legs));
}
