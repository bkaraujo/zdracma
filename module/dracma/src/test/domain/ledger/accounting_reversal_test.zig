//! Reversals of installments and refunds of items.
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
const card = fixture.card;
const market = fixture.market;
const reversal = @import("domain/ledger.zig").transaction.reversal;

const bought = d(2027, 2, 5);
const credited = d(2027, 3, 10);

fn count(book: *Book, id: t.Id, kind: @import("domain/ledger.zig").transaction.LegKind) !usize {
    return (try book.get(id).only(book.scratch(), kind)).len;
}

test "mirrors the legs of a reversed installment" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const id = try book.buy(20000, .{ .total = 2 }, bought);
    try equal(.none, book.get(id).status());
    try t.expectDone(try book.reverse(id, &.{.{ .installment = 1, .day = credited }}, &.{}));
    try equal(.partial, book.get(id).status());
    try equal(@as(usize, 2), try count(&book, id, .reversal));
    const first = book.get(id).legs[4];
    try equal(credited, book.get(id).effective(first));
    try t.expectDone(try book.reverse(id, &.{ .{ .installment = 2, .day = credited }, .{ .installment = 1, .day = credited } }, &.{}));
    try equal(.whole, book.get(id).status());
    try equal(first.id, book.get(id).legs[4].id);
    try t.expectDone(try book.reverse(id, &.{.{ .installment = 1, .day = bought }}, &.{}));
    try equal(bought, book.get(id).effective(book.get(id).legs[4]));
    try t.expectDone(try book.reverse(id, &.{}, &.{}));
    try equal(.none, book.get(id).status());
    try t.expectKey("transaction.installment.not_found", try book.reverse(id, &.{.{ .installment = 3, .day = credited }}, &.{}));
    try equal(@as(usize, 4), book.get(id).legs.len);
}

test "reverses what is paid at once" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const id = try book.pay(100, bought);
    try t.expectDone(try book.reverse(id, &.{.{ .installment = 0, .day = credited }}, &.{}));
    const stored = book.get(id);
    try equal(.whole, stored.status());
    try expect(stored.legs[2].installment == null);
    try equal(credited, stored.effective(stored.legs[2]));
    try equal(bought, stored.effective(stored.legs[0]));
    try equal(@as(i64, 100), stored.amount().cents);
}

test "keeps the reversals when the purchase is edited, and refuses to change them" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const id = try book.buy(30000, .{ .total = 3 }, bought);
    try t.expectDone(try book.reverse(id, &.{.{ .installment = 2, .day = credited }}, &.{}));
    var sent: reversal.ReverseSpec = .{ .id = id, .source = book.source() };
    sent.days = &.{};
    try t.expectDone(try book.send(.{ .id = id, .description = "Outra", .legs = &.{ out(card, 30000), in(market, 30000) }, .source = book.source() }));
    try equal(.partial, book.get(id).status());
    try equal(@as(i64, 30000), book.get(id).amount().cents);
    const changed = "transaction.reversal.changed";
    try t.expectKey(changed, try book.update(id, &.{ out(card, 60000), in(market, 60000) }));
    try t.expectKey(changed, try book.resend(id, 2, 100));
    try t.expectDone(try book.resend(id, 1, 100));
    const legs = try book.scratch().dupe(t.Leg, try book.get(id).only(book.scratch(), .purchase));
    legs[2].account = fixture.bank_a;
    legs[3].account = fixture.rent;
    try t.expectKey("transaction.installments.accounts", try book.update(id, legs));
    for (legs) |*leg| {
        leg.account = if (leg.direction == .incoming) fixture.rent else card;
    }
    try t.expectKey(changed, try book.update(id, legs));
}

test "refuses a new leg in a reversed installment that nothing undoes" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const id = try book.pay(100, bought);
    try t.expectDone(try book.reverse(id, &.{.{ .installment = 0, .day = credited }}, &.{}));
    const extra = [_]t.Leg{ out(fixture.bank_a, 100), in(market, 100), out(fixture.bank_b, 5), in(fixture.rent, 5) };
    try t.expectKey("transaction.reversal.changed", try book.update(id, &extra));
}

test "gives back an item" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const spec = try book.draft(bought, &.{ out(card, 5000), t.item(in(market, 3000), "Fone"), t.item(in(market, 2000), "Cabo") });
    try t.expectDone(try book.create(spec));
    const id = spec.id;
    try t.expectKey("transaction.refund.item", try book.reverse(id, &.{}, &.{.{ .item = "Capa", .amount = .of(100), .day = credited }}));
    try t.expectKey("transaction.refund.over", try book.reverse(id, &.{}, &.{.{ .item = "Fone", .amount = .of(5001), .day = credited }}));
    try t.expectKey("transaction.split.not_positive", try book.reverse(id, &.{}, &.{.{ .item = "Fone", .amount = .of(0), .day = credited }}));
    const refund: reversal.Refund = .{ .item = "Fone", .amount = .of(1000), .day = credited };
    try t.expectDone(try book.reverse(id, &.{}, &.{refund}));
    try equal(.partial, book.get(id).status());
    const legs = try book.get(id).only(book.scratch(), .refund);
    try equal(market, legs[0].account);
    try equal(card, legs[1].account);
    try std.testing.expectEqualStrings("Fone", legs[0].memo.?);
    try t.expectDone(try book.reverse(id, &.{}, &.{ refund, .{ .item = "Cabo", .amount = .of(500), .day = credited } }));
    try equal(legs[0].id, (try book.get(id).only(book.scratch(), .refund))[0].id);
    try t.expectDone(try book.reverse(id, &.{}, &.{}));
    try equal(@as(usize, 0), try count(&book, id, .refund));
}

test "returns the item to who paid for it" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const spec = try book.draft(bought, &.{
        t.item(out(card, 30), "Capa"), t.item(out(fixture.bank_a, 20), "Fone"), t.item(in(market, 30), "Capa"), t.item(in(market, 20), "Fone"),
    });
    try t.expectDone(try book.create(spec));
    try t.expectDone(try book.reverse(spec.id, &.{}, &.{.{ .item = "Fone", .amount = .of(10), .day = credited }}));
    try equal(fixture.bank_a, (try book.get(spec.id).only(book.scratch(), .refund))[1].account);
}

test "has no payer but the fallback in a transaction without legs out" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const legs = [_]t.Leg{t.item(in(market, 10), "Fone")};
    try book.ledger.transactions.put(.{ .id = fixture.id(500), .date = bought, .legs = &legs });
    try t.expectDone(try book.reverse(fixture.id(500), &.{}, &.{.{ .item = "Fone", .amount = .of(10), .day = credited }}));
}

fn fails(allocator: std.mem.Allocator) !void {
    var book: Book = try .init(allocator);
    defer book.deinit();
    const spec = try book.draft(bought, &.{ out(card, 50), t.item(in(market, 50), "Fone") });
    _ = try book.create(spec);
    _ = try book.reverse(spec.id, &.{.{ .installment = 0, .day = credited }}, &.{.{ .item = "Fone", .amount = .of(10), .day = credited }});
    _ = try book.reverse(spec.id, &.{.{ .installment = 0, .day = credited }}, &.{});
    _ = try book.update(spec.id, spec.legs);
}

test "survives the lack of memory" {
    try std.testing.checkAllAllocationFailures(gpa, fails, .{});
}

test "gives back no more than was paid, with refunds and reversals together" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const spec = try book.draft(bought, &.{ out(card, 5000), t.item(in(market, 5000), "Fone") });
    try t.expectDone(try book.create(spec));
    const refund: reversal.Refund = .{ .item = "Fone", .amount = .of(1000), .day = credited };
    const whole: reversal.Day = .{ .installment = 0, .day = credited };
    try t.expectDone(try book.reverse(spec.id, &.{}, &.{refund}));
    try t.expectKey("transaction.refund.over", try book.reverse(spec.id, &.{whole}, &.{refund}));
    try t.expectDone(try book.reverse(spec.id, &.{whole}, &.{}));
    try equal(.whole, book.get(spec.id).status());
}

test "an edit does not leave the purchase under what was given back" {
    var book: Book = try .init(gpa);
    defer book.deinit();
    const spec = try book.draft(t.d(2026, 10, 5), &.{ t.out(fixture.bank_a, 100), t.item(t.in(fixture.market, 100), "Fone") });
    try t.expectDone(try book.create(spec));
    try t.expectDone(try book.reverse(spec.id, &.{}, &.{.{ .item = "Fone", .amount = .of(50), .day = t.d(2026, 10, 9) }}));
    const less = [_]t.Leg{ t.out(fixture.bank_a, 40), t.item(t.in(fixture.market, 40), "Fone") };
    try t.expectKey("transaction.refund.over", try book.update(spec.id, &less));
    // One written so before may still change.
    var stored = book.get(spec.id);
    const legs = try book.scratch().dupe(t.Leg, stored.legs);
    for (legs[0..2]) |*leg| leg.amount = .of(40);
    stored.legs = legs;
    try book.ledger.transactions.put(stored);
    try t.expectDone(try book.update(spec.id, &less));
}
