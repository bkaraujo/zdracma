const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;

const kits = @import("../domain/book.zig");
const fixture = @import("../domain/fixture.zig");

test "an account that is not in the ledger has no name and no path" {
    const replicas = @import("domain/replication/replica.zig");
    var replica = try replicas.Replica.init(std.testing.allocator, @splat(1), .{ @splat(11), @splat(12), @splat(13), @splat(14), @splat(15) });
    defer replica.deinit();

    const entries = @import("application/usecases/entries_use_case.zig");
    const use_case: entries.EntriesUseCase = .{ .ledger = &replica.ledger };
    try equalText("—", use_case.name(@splat(99)));
    try equalText("—", try use_case.path(std.testing.allocator, @splat(99)));
    try equalText("Despesas", use_case.name(@splat(15)));
}

test "Parcelamentos: the last month is that of the last installment to pay, not of one reversed" {
    var book: kits.Book = try .init(std.testing.allocator);
    defer book.deinit();
    const entries = @import("application/usecases/entries_use_case.zig");
    const use_case: entries.EntriesUseCase = .{ .ledger = &book.ledger };
    const id = try book.buy(1500, .{ .total = 3 }, kits.d(2026, 8, 20));

    const date = @import("domain/shared/date.zig");
    const month: date.YearMonth = .{ .year = 2026, .month = 8 };
    try equal(date.YearMonth{ .year = 2026, .month = 10 }, (try use_case.installments(book.scratch(), month, "")).last.?);
    try kits.expectDone(try book.reverse(id, &.{.{ .installment = 3, .day = kits.d(2026, 9, 1) }}, &.{}));
    try equal(date.YearMonth{ .year = 2026, .month = 9 }, (try use_case.installments(book.scratch(), month, "")).last.?);
    try equal(@as(?date.YearMonth, null), (try use_case.installments(book.scratch(), .{ .year = 2026, .month = 9 }, "")).last);
}

test "a group of Despesas has the same color in every screen, whatever the order it was made in" {
    var book: kits.Book = try .init(std.testing.allocator);
    defer book.deinit();
    const records = @import("application/usecases/records_use_case.zig");
    const use_case: records.RecordsUseCase = .{ .ledger = &book.ledger };
    try book.ledger.chart.put(.{ .id = fixture.id(60), .parent = fixture.expense, .type = .expense, .name = "Alimentação" });
    try book.ledger.chart.put(.{ .id = fixture.id(61), .parent = fixture.id(60), .type = .expense, .name = "Padaria" });
    const scratch = book.scratch();
    const chart = try use_case.chart(scratch, kits.d(2026, 10, 1), "");
    var seen: u32 = 0;
    for (chart.rows) |row| {
        if (row.color == 0) continue;
        seen += 1;
        try equal(row.color, try use_case.colorOf(scratch, row.id));
    }
    try equal(@as(u32, 3), seen);
    try equal(@as(u32, 1), try use_case.colorOf(scratch, fixture.id(61)));
    try equal(@as(u32, 0), try use_case.colorOf(scratch, fixture.bank_a));
}

test "Importação: a line of a month closed is not one already in the ledger" {
    var book: kits.Book = try .init(std.testing.allocator);
    defer book.deinit();
    const documents = @import("domain/importing/document.zig");
    const lines = [_]documents.ParsedLine{
        .{ .date = kits.d(2026, 9, 30), .name = "MERCADO", .amount = .of(-5) }, .{ .date = kits.d(2026, 10, 2), .name = "PADARIA", .amount = .of(-7) },
    };
    var paid = try book.draft(kits.d(2026, 10, 2), &.{ kits.out(fixture.bank_a, 7), kits.in(fixture.market, 7) });
    paid.name = "PADARIA";
    try kits.expectDone(try book.create(paid));
    book.ledger.close(.{ .year = 2026, .month = 9 });
    const sent: documents.Document = .{ .issuer = .flash, .from = lines[0].date, .to = lines[1].date, .declared = .of(-12), .lines = &lines };
    const reviews = @import("application/usecases/review_use_case.zig");
    const use_case: reviews.ReviewUseCase = .{ .ledger = &book.ledger };
    const found = (try use_case.review(book.scratch(), sent, fixture.bank_a, &.{})).done;
    try equal(@as(u32, 1), found.duplicates);
    try equal(@as(u32, 0), found.count);
}
