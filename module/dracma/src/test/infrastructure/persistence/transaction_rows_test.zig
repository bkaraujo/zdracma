const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const fixture = @import("../../domain/fixture.zig");
const model = @import("domain/ledger/transaction.zig");
const splits = @import("infrastructure/persistence/split_row_mapper.zig");
const headers = @import("infrastructure/persistence/transaction_row_mapper.zig");

const one = "00000000-0000-0000-0000-000000000001";
const two = "00000000-0000-0000-0000-000000000002";
const three = "00000000-0000-0000-0000-000000000003";

test "the statements are made of the names of the tables" {
    const sqls = @import("commons/persistence/repository/sql.zig");
    const header = sqls.Sql(headers.table);
    try equalText(
        "update transaction set num_installment_total = $1, dat_posted_on = $2, txt_name = $3, txt_description = $4, " ++
            "txt_note = $5, tms_updated_at = $6 where id_transaction = $7",
        header.update,
    );
    const split = sqls.Sql(splits.table);
    try expect(std.mem.indexOf(u8, split.update, "cod_transaction") == null);

    const statements = @import("infrastructure/persistence/postgres_transaction_repository.zig").statements;
    try equalText("delete from transaction_split where cod_transaction = $1", statements.drop_legs);
    try equalText(
        "cod_account in (select id_account from account where cod_ledger = $1) order by cod_transaction, num_split",
        statements.legs,
    );
    try equalText(
        "id_transaction in (select cod_transaction from transaction_split where cod_account in (select id_account from account " ++
            "where cod_ledger = $1)) order by tms_created_at, id_transaction",
        statements.transactions,
    );
    try equalText("select dat_closed_until from ledger where id_ledger = $1", statements.closed);
}

test "days and amounts as the server writes them" {
    const texts = @import("infrastructure/persistence/cell_text.zig");
    try equal(@as(u16, 2026), (try texts.day("2026-02-28")).year);
    for ([_][]const u8{ "2026-02-30", "2026/02/28", "2026-2-28", "20x6-02-28" }) |bad| try std.testing.expectError(error.BadRow, texts.day(bad));
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    try equalText("0007-03-09", try texts.dayText(arena.allocator(), .{ .year = 7, .month = 3, .day = 9 }));

    const month = @import("domain/shared/date.zig").YearMonth;
    try equal(month{ .year = 2026, .month = 2 }, try texts.monthClosed("2026-02-28"));
    try equal(month{ .year = 9999, .month = 12 }, try texts.monthClosed("10000-01-31"));
    for ([_][]const u8{ "2026-02-30", "infinity", "" }) |bad| try std.testing.expectError(error.BadRow, texts.monthClosed(bad));

    try equal(@as(u16, 2026), (try texts.keptDay("2026-02-28")).year);
    var parcel = splitCells();
    parcel[6] = "10000-01-31";
    try equal(@import("domain/shared/date.zig").greatest, (try splits.map(arena.allocator(), parcel)).leg.due.?);

    try equal(@as(i64, -1230), try texts.cents("-12.3"));
    try equal(@as(i64, 1205), try texts.cents("12.05"));
    try equal(@as(i64, 1200), try texts.cents("12"));
    for ([_][]const u8{ "", "-", ".5", "1.234", "1.x", "1x", "99999999999999999999" }) |bad| try std.testing.expectError(error.BadRow, texts.cents(bad));
    try equalText("-12.30", try texts.centsText(arena.allocator(), -1230));
    try equalText("0.05", try texts.centsText(arena.allocator(), 5));

    try equal(@as(u8, 255), try texts.whole(u8, "255.0"));
    try std.testing.expectError(error.BadRow, texts.whole(u8, "256"));
    try std.testing.expectError(error.BadRow, texts.whole(u8, "999"));
    try std.testing.expectError(error.BadRow, texts.whole(u8, ".5"));
}

fn headerCells() headers.Cells {
    return .{ one, "3", "2026-12-10", "MERCADO X", null, "nota", "t", "t" };
}

test "a row of transaction is a transaction without legs, and the way back" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const found = try headers.map(arena.allocator(), headerCells());
    try equal(fixture.id(1), found.id);
    try equal(@as(u16, 3), found.installments);
    try equalText("MERCADO X", found.name.?);
    try expect(found.description == null and found.legs.len == 0);
    try equalText("nota", found.note.?);

    for ([_]usize{ 0, 1, 2 }) |column| {
        var row = headerCells();
        row[column] = "x";
        try std.testing.expectError(error.BadRow, headers.map(arena.allocator(), row));
        row[column] = null;
        try std.testing.expectError(error.BadRow, headers.map(arena.allocator(), row));
    }

    const written = try headers.values(arena.allocator(), found);
    try equalText(one, written[0].?);
    try equalText("3", written[1].?);
    try equalText("2026-12-10", written[2].?);
    try expect(written[4] == null);
    try equalText("now", written[7].?);
}

fn splitCells() splits.Cells {
    return .{ two, one, three, "1", "-50.00", "2", "2027-01-10", "0", "1", "Pão", three, "t", "t" };
}

test "a row of transaction_split is a leg: the sign is the direction" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const found = try splits.map(arena.allocator(), splitCells());
    try equal(fixture.id(1), found.transaction);
    try equal(@as(u16, 1), found.position);
    try equal(model.Direction.outgoing, found.leg.direction);
    try equal(@as(i64, 5000), found.leg.amount.cents);
    try equal(@as(?u16, 2), found.leg.installment);
    try equal(@as(u8, 10), found.leg.due.?.day);
    try equal(@as(?bool, false), found.leg.realized);
    try equal(model.LegKind.reversal, found.leg.kind);
    try equalText("Pão", found.leg.memo.?);
    try equal(fixture.id(3), found.leg.item.?);

    var plain = splitCells();
    plain[4] = "50";
    plain[5] = null;
    plain[6] = null;
    plain[7] = "1";
    plain[8] = "0";
    plain[9] = null;
    plain[10] = null;
    const paid = try splits.map(arena.allocator(), plain);
    try equal(model.Direction.incoming, paid.leg.direction);
    try expect(paid.leg.installment == null and paid.leg.due == null and paid.leg.memo == null and paid.leg.item == null);
    try equal(@as(?bool, true), paid.leg.realized);
    try equal(model.LegKind.purchase, paid.leg.kind);

    for ([_]usize{ 0, 1, 2, 3, 4, 5, 6, 8, 10 }) |column| {
        var row = splitCells();
        row[column] = "x";
        try std.testing.expectError(error.BadRow, splits.map(arena.allocator(), row));
    }
    for ([_]usize{ 0, 1, 2, 3, 4, 7, 8 }) |column| {
        var row = splitCells();
        row[column] = null;
        try std.testing.expectError(error.BadRow, splits.map(arena.allocator(), row));
    }
    var refund = splitCells();
    refund[8] = "2";
    try equal(model.LegKind.refund, (try splits.map(arena.allocator(), refund)).leg.kind);
    refund[8] = "3";
    try std.testing.expectError(error.BadRow, splits.map(arena.allocator(), refund));
}

test "a leg is written signed, with its mark and its kind" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var leg: model.Leg = .{ .id = fixture.id(2), .account = fixture.id(3), .direction = .outgoing, .amount = .of(5000) };
    const plain = try splits.values(a, .{ .transaction = fixture.id(1), .position = 1, .leg = leg });
    try equalText(two, plain[0].?);
    try equalText(one, plain[1].?);
    try equalText("-50.00", plain[4].?);
    try expect(plain[5] == null and plain[6] == null and plain[9] == null and plain[10] == null);
    try equalText("1", plain[7].?);
    try equalText("0", plain[8].?);

    leg.direction = .incoming;
    leg.installment = 2;
    leg.due = .{ .year = 2027, .month = 1, .day = 10 };
    leg.realized = false;
    leg.kind = .reversal;
    leg.memo = "Pão";
    leg.item = fixture.id(3);
    const full = try splits.values(a, .{ .transaction = fixture.id(1), .position = 2, .leg = leg });
    try equalText("50.00", full[4].?);
    try equalText("2", full[5].?);
    try equalText("2027-01-10", full[6].?);
    try equalText("0", full[7].?);
    try equalText("1", full[8].?);
    try equalText(three, full[10].?);
    leg.kind = .refund;
    try equalText("2", (try splits.values(a, .{ .transaction = fixture.id(1), .position = 2, .leg = leg }))[8].?);
}

test "the legs hang from their transactions, which are realized when every leg is" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const day: @import("domain/shared/date.zig").Date = .{ .year = 2026, .month = 12, .day = 1 };
    const found = [_]model.Transaction{
        .{ .id = fixture.id(1), .date = day, .description = "A", .legs = &.{} },
        .{ .id = fixture.id(2), .date = day, .description = "B", .legs = &.{} },
    };
    const leg: model.Leg = .{ .id = fixture.id(10), .account = fixture.bank_a, .direction = .outgoing, .amount = .of(1), .realized = true };
    var planned = leg;
    planned.realized = false;
    const rows = [_]splits.Split{
        .{ .transaction = fixture.id(1), .position = 1, .leg = leg },
        .{ .transaction = fixture.id(1), .position = 2, .leg = leg },
        .{ .transaction = fixture.id(2), .position = 1, .leg = planned },
    };

    const store = @import("domain/ledger/store.zig");
    var into: store.Transactions = .init(gpa);
    defer into.deinit();

    const assembler = @import("infrastructure/persistence/transaction_assembler.zig");
    try assembler.assemble(a, &into, &found, &rows);
    try equal(@as(usize, 2), into.find(fixture.id(1)).?.legs.len);
    try expect(into.find(fixture.id(1)).?.realized);
    try expect(!into.find(fixture.id(2)).?.realized);
    try equal(@as(u64, 1), into.find(fixture.id(1)).?.written);

    const stray = [_]splits.Split{.{ .transaction = fixture.id(9), .position = 1, .leg = leg }};
    try std.testing.expectError(error.BadRow, assembler.assemble(a, &into, &found, &stray));

    const back = try assembler.splitsOf(a, into.find(fixture.id(1)).?.*);
    try equal(@as(u16, 2), back[1].position);
    try equal(fixture.id(1), back[1].transaction);

    var crowded = into.find(fixture.id(1)).?.*;
    const many = try a.alloc(@TypeOf(leg), 65_536);
    @memset(many, leg);
    crowded.legs = many;
    try std.testing.expectError(error.TooManyLegs, assembler.splitsOf(a, crowded));
}
