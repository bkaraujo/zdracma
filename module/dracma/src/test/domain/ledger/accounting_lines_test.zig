//! An entry as lines (pairs of legs), and the reversals and refunds it keeps.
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
const lines = @import("domain/ledger.zig").transaction.lines;
const reversal = @import("domain/ledger.zig").transaction.reversal;

test "a split pairs by parts; the lines write their legs again, the same" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const spec = try book.draft(d(2026, 12, 10), &.{ out(fixture.card, 5000), t.item(in(fixture.market, 3000), "Fone"), in(fixture.rent, 2000) });
    try t.expectDone(try book.create(spec));
    const stored = book.get(spec.id);
    const found = try lines.of(book.scratch(), stored, .purchase);
    try equal(@as(usize, 2), found.len);
    try equal(fixture.card, found[0].from);
    try equal(fixture.market, found[0].to);
    try equal(@as(i64, 3000), found[0].amount.cents);
    try std.testing.expectEqualStrings("Fone", found[0].memo.?);
    try equal(fixture.rent, found[1].to);
    try equal(@as(i64, 2000), found[1].amount.cents);
    try equal(d(2026, 12, 10), lines.day(stored, found[1]));
    try equal(@as(usize, 0), (try lines.of(book.scratch(), stored, .undoing)).len);
    const legs = try lines.legsOf(book.scratch(), found, book.source());
    try equal(@as(usize, 4), legs.len);
    try equal(@as(i64, 5000), (@import("domain/ledger.zig").transaction.Transaction{ .id = spec.id, .date = stored.date, .legs = legs }).amount().cents);
    try t.expectDone(try book.update(spec.id, legs));
    const moved = try lines.legsOf(book.scratch(), try lines.of(book.scratch(), book.get(spec.id), .purchase), book.source());
    try t.expectDone(try book.send(.{ .id = spec.id, .description = "Loja", .date = d(2026, 12, 15), .legs = moved, .source = book.source() }));
    try equal(d(2026, 12, 15), book.get(spec.id).date);
    try equal(d(2026, 12, 15), lines.day(book.get(spec.id), (try lines.of(book.scratch(), book.get(spec.id), .purchase))[0]));
}

test "installments are lines of their own, each on its day; reversals and refunds are the lines of what undoes" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const plan = try book.buy(30000, .{ .total = 3 }, d(2026, 11, 10));
    const stored = book.get(plan);
    const found = try lines.of(book.scratch(), stored, .purchase);
    try equal(@as(usize, 3), found.len);
    try equal(@as(?u16, 3), found[2].installment);
    try equal(d(2027, 1, 10), lines.day(stored, found[2]));
    try t.expectDone(try book.reverse(plan, &.{ .{ .installment = 2, .day = d(2026, 12, 20) }, .{ .installment = 3, .day = d(2026, 12, 21) } }, &.{}));
    const undoing = try lines.of(book.scratch(), book.get(plan), .undoing);
    try equal(@as(usize, 2), undoing.len);
    try equal(fixture.card, undoing[0].to);
    try equal(@import("domain/ledger.zig").transaction.LegKind.reversal, undoing[0].kind);
    const kept = try reversal.kept(book.scratch(), book.get(plan));
    try equal(@as(usize, 2), kept.days.len);
    try equal(d(2026, 12, 20), kept.days[0].day);
    try equal(@as(usize, 0), kept.refunds.len);

    const spec = try book.draft(d(2026, 12, 10), &.{
        t.numbered(out(fixture.card, 2500), 1, null), t.numbered(t.item(in(fixture.market, 2500), "Fone"), 1, null),
        t.numbered(out(fixture.card, 2500), 2, null), t.numbered(t.item(in(fixture.market, 2500), "Fone"), 2, null),
    });
    try t.expectDone(try book.create(spec));
    try t.expectDone(try book.reverse(spec.id, &.{.{ .installment = 1, .day = d(2026, 12, 11) }}, &.{.{ .item = "Fone", .amount = .of(1000), .day = d(2026, 12, 12) }}));
    const both = try reversal.kept(book.scratch(), book.get(spec.id));
    try equal(@as(usize, 1), both.days.len);
    try equal(@as(usize, 1), both.refunds.len);
    try std.testing.expectEqualStrings("Fone", both.refunds[0].item);
    try equal(@as(i64, 1000), both.refunds[0].amount.cents);
    try t.expectDone(try book.reverse(spec.id, both.days, both.refunds));
    try equal(@as(usize, 2), (try lines.of(book.scratch(), book.get(spec.id), .undoing)).len);
}

test "legs of nothing and legs of one side only make no line" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    var legs = [_]t.Leg{ in(fixture.market, 10), out(fixture.card, 0), in(fixture.rent, 0) };
    legs[2].item = fixture.id(9);
    const lonely: @import("domain/ledger.zig").transaction.Transaction = .{ .id = fixture.id(1), .date = d(2026, 1, 1), .legs = legs[0..1] };
    try equal(@as(usize, 0), (try lines.of(book.scratch(), lonely, .purchase)).len);
    const empty: @import("domain/ledger.zig").transaction.Transaction = .{ .id = fixture.id(2), .date = d(2026, 1, 1), .legs = legs[1..] };
    const nothing = try lines.of(book.scratch(), empty, .purchase);
    try equal(@as(usize, 1), nothing.len);
    try equal(fixture.id(9), nothing[0].item.?);
    const two = [_]t.Leg{ out(fixture.card, 3), out(fixture.bank_a, 2), in(fixture.market, 5) };
    const joined: @import("domain/ledger.zig").transaction.Transaction = .{ .id = fixture.id(4), .date = d(2026, 1, 1), .legs = &two };
    const parts = try lines.of(book.scratch(), joined, .purchase);
    try equal(@as(usize, 2), parts.len);
    try equal(fixture.bank_a, parts[1].from);
    var paid = [_]t.Leg{ out(fixture.card, 5), in(fixture.market, 5) };
    paid[0].kind = .refund;
    paid[0].memo = "x";
    paid[1].kind = .refund;
    paid[1].direction = .outgoing;
    const odd: @import("domain/ledger.zig").transaction.Transaction = .{ .id = fixture.id(3), .date = d(2026, 1, 1), .legs = &paid };
    const kept = try reversal.kept(book.scratch(), odd);
    // One without the memo is kept, as the refund of no item.
    try equal(@as(usize, 2), kept.refunds.len);
    try std.testing.expectEqualStrings("", kept.refunds[1].item);
}

test "the line of a refund has the memo of the item given back, not of the leg that paid" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const spec = try book.draft(d(2026, 12, 10), &.{ t.item(out(fixture.card, 5000), "Cartão"), t.item(in(fixture.market, 5000), "Fone") });
    try t.expectDone(try book.create(spec));
    try t.expectDone(try book.reverse(spec.id, &.{}, &.{.{ .item = "Fone", .amount = .of(100), .day = d(2026, 12, 20) }}));
    const undoing = try lines.of(book.scratch(), book.get(spec.id), .undoing);
    try std.testing.expectEqualStrings("Fone", undoing[0].memo.?);
}
