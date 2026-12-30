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

test "a total by month is of its account, realized or planned; a row that is none is a bad row" {
    const found = try rows.total(gpa, .{ one, "2026-12-01", "1", "120.50", "0.00" });
    try std.testing.expectEqualDeep(@TypeOf(found){
        .account = try rows.id(one),
        .month = .{ .year = 2026, .month = 12 },
        .realized = true,
        .incoming = .of(12050),
        .outgoing = .zero,
    }, found);
    try expect(!(try rows.total(gpa, .{ one, "2026-12-01", "0", "0", "1" })).realized);
    try failing(error.BadRow, rows.total(gpa, .{ one, null, "1", "0", "0" }));
    try failing(error.BadRow, rows.total(gpa, .{ one, "2026-12-01", null, "0", "0" }));
    try failing(error.BadRow, rows.total(gpa, .{ one, "2026-12-01", "1", null, "0" }));
    try failing(error.BadRow, rows.total(gpa, .{ one, "2026-12-01", "1", "0", null }));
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
    try equal(@as(u32, 3), (try rows.rule(scratch, .{ one, "UBER", two, "3" })).uses);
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
    try failing(error.BadRow, rows.rule(scratch, .{ one, null, two, "1" }));
    try failing(error.BadRow, rows.rule(scratch, .{ one, "UBER", two, null }));
}
