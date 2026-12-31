const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const failing = std.testing.expectError;
const gpa = std.testing.allocator;
const strings = std.testing.expectEqualStrings;

const rows = @import("infrastructure/persistence/finance_rows.zig");

const one = "01010101-0101-4101-8101-010101010101";
const two = "02020202-0202-4202-8202-020202020202";

test "the SQL of the ledger names every column of the Java's, with the ledger" {
    try expect(std.mem.startsWith(u8, rows.read_accounts, "select id_account, cod_ledger, num_sequence"));
    try expect(std.mem.indexOf(u8, rows.upsert_account, "values ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)") != null);
    try expect(std.mem.indexOf(u8, rows.upsert_transaction, "values ($1, $2, $3, $4, $5, $6, $7, clock_timestamp(), now())") != null);
    try expect(std.mem.indexOf(u8, rows.insert_split, "(cod_ledger, id_split, cod_transaction") != null);
}

test "a total by month has what the account moved and held; a row that is none is a bad row" {
    const cells: [rows.total_columns.len]?[]const u8 = .{ one, "2026-12-01", "120.50", "0.00", "1", "2", "3", "-4.05", "5" };
    const found = try rows.total(gpa, cells);
    try std.testing.expectEqualDeep(@TypeOf(found){
        .account = try rows.id(one),
        .month = .{ .year = 2026, .month = 12 },
        .incoming = .of(12050),
        .outgoing = .zero,
        .planned_incoming = .of(100),
        .planned_outgoing = .of(200),
        .installments = .of(300),
        .balance = .of(-405),
        .balance_planned = .of(500),
    }, found);
    for (0..cells.len) |at| {
        var missing = cells;
        missing[at] = null;
        try failing(error.BadRow, rows.total(gpa, missing));
    }
}

test "ids go as an array of uuid; a boolean of the server is t" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();
    try strings("{}", try rows.array(scratch, &.{}));
    const first = try rows.id(one);
    const second = try rows.id(two);
    try strings("{" ++ one ++ "," ++ two ++ "}", try rows.array(scratch, &.{ first, second }));
    try expect(rows.flagOf("t") and !rows.flagOf("f") and !rows.flagOf(null));
    try failing(error.BadRow, rows.id(null));
    try failing(error.BadRow, rows.id("x"));
}

test "the rows of the budgets, projects, items and rules become the domain's, copied" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();
    const lines = [_]rows.Planned{
        try rows.planned(.{ "2026", one, "1", "10.50" }),
        try rows.planned(.{ "2026", one, "2", "1" }),
        try rows.planned(.{ "2027", two, "12", "3.00" }),
    };
    const budgets = try rows.budgetsOf(scratch, &lines);
    try equal(@as(usize, 2), budgets.len);
    try equal(@as(usize, 2), budgets[0].items.len);
    try equal(@as(i64, 1050), budgets[0].items[0].amount.cents);
    try equal(@as(u16, 2027), budgets[1].year);
    try equal(@as(usize, 0), (try rows.budgetsOf(scratch, &.{})).len);

    try strings("Casa", (try rows.group(scratch, .{ one, "Casa" })).name);
    const kept = try rows.project(scratch, .{ one, "Reforma", two, "2026-12-01" });
    try expect(kept.project.group != null and kept.archived.?.day == 1);
    const open = try rows.project(scratch, .{ one, "Viagem", null, null });
    try expect(open.project.group == null and open.archived == null);
    try equal(@as(i64, 25000), (try rows.item(scratch, .{ one, two, one, "Piso", "250.00" })).expected.cents);
    const bare = try rows.rule(scratch, .{ one, "UBER", two, "3", null, null });
    try equal(@as(u32, 3), bare.uses);
    try expect(bare.category != null and bare.description == null and bare.note == null);
    const full = try rows.rule(scratch, .{ one, "UBER", null, "3", "Corrida", "Trabalho" });
    try expect(full.category == null);
    try strings("Corrida", full.description.?);
    try strings("Trabalho", full.note.?);
}

test "a row that is not of the ledger is a bad row" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();
    try failing(error.BadRow, rows.planned(.{ null, one, "1", "1" }));
    try failing(error.BadRow, rows.planned(.{ "2026", one, null, "1" }));
    try failing(error.BadRow, rows.planned(.{ "2026", one, "13", "1" }));
    try failing(error.BadRow, rows.planned(.{ "2026", one, "0", "1" }));
    try failing(error.BadRow, rows.planned(.{ "2026", one, "1", null }));
    try failing(error.BadRow, rows.group(scratch, .{ one, null }));
    try failing(error.BadRow, rows.project(scratch, .{ one, null, null, null }));
    try failing(error.BadRow, rows.item(scratch, .{ one, two, one, null, "1" }));
    try failing(error.BadRow, rows.item(scratch, .{ one, two, one, "Piso", null }));
    try failing(error.BadRow, rows.rule(scratch, .{ one, null, two, "1", null, null }));
    try failing(error.BadRow, rows.rule(scratch, .{ one, "UBER", two, null, null, null }));
}
