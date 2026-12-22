const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const gpa = std.testing.allocator;

const fixture = @import("../../domain/fixture.zig");
const Account = @import("domain/ledger/chart.zig").Account;
const kind = @import("domain/ledger/kind.zig");
const mapper = @import("infrastructure/persistence/account_row_mapper.zig");
const assemblers = @import("infrastructure/persistence/chart_assembler.zig");

const one = "00000000-0000-0000-0000-000000000001";
const two = "00000000-0000-0000-0000-000000000002";

fn cells() mapper.Cells {
    return .{ one, "ledger", "7", two, "Mercado", "EXPENSE", "0", null, null, "t", "t", "0" };
}

test "the statements are made of the names of the table" {
    const sqls = @import("commons/persistence/repository/sql.zig");
    const sql = sqls.Sql(mapper.table);
    const columns = "id_account, cod_ledger, num_sequence, cod_parent, txt_name, txt_type, flg_opening_equity, num_closing_day, num_due_day, " ++
        "tms_created_at, tms_updated_at, flg_inactive";
    try equalText("select " ++ columns ++ " from account", sql.select_all);
    try equalText("select " ++ columns ++ " from account where cod_ledger = $1 order by num_sequence", sql.selectWhere("cod_ledger = $1 order by num_sequence"));
    try equalText("delete from account where id_account = $1", sql.delete);
    // An update keeps the ledger, the order, the opening balance and the creation.
    try equalText(
        "update account set cod_parent = $1, txt_name = $2, txt_type = $3, num_closing_day = $4, num_due_day = $5, " ++
            "tms_updated_at = $6, flg_inactive = $7 where id_account = $8",
        sql.update,
    );
}

fn read(row: mapper.Cells) !Account {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    return mapper.map(arena.allocator(), row);
}

test "a row is an account" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const account = try mapper.map(arena.allocator(), cells());
    try equalText("Mercado", account.name);
    try equal(fixture.id(1), account.id);
    try equal(fixture.id(2), account.parent.?);
    try equal(kind.Type.expense, account.type);
    try equal(@as(u32, 7), account.sequence);
    try std.testing.expect(!account.inactive and account.closing_day == null and account.due_day == null);

    var root = cells();
    root[3] = null;
    root[11] = "1";
    root[7] = "5";
    root[8] = "12.0";
    const inactive = try read(root);
    try std.testing.expect(inactive.parent == null and inactive.inactive);
    try equal(@as(?u8, 5), inactive.closing_day);
    try equal(@as(?u8, 12), inactive.due_day);
}

test "a row that is not an account is refused" {
    for ([_]usize{ 0, 2, 3, 5, 7, 8 }) |column| {
        var row = cells();
        row[column] = "x";
        try std.testing.expectError(error.BadRow, read(row));
    }
    for ([_]usize{ 0, 2, 4, 5, 11 }) |column| {
        var row = cells();
        row[column] = null;
        try std.testing.expectError(error.BadRow, read(row));
    }
}

test "an account is written in every column, the times as the server's now" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const plain = try mapper.values(arena.allocator(), .{ .id = fixture.id(1), .parent = fixture.id(2), .name = "Mercado", .type = .expense, .sequence = 7 });
    try equalText(one, plain[0].?);
    try equalText("00000000-0000-0000-0000-000000000000", plain[1].?);
    try equalText("7", plain[2].?);
    try equalText(two, plain[3].?);
    try equalText("EXPENSE", plain[5].?);
    try std.testing.expect(plain[7] == null and plain[8] == null);
    try equalText("now", plain[10].?);
    try equalText("0", plain[11].?);

    const card = try mapper.values(arena.allocator(), .{ .id = fixture.id(1), .parent = null, .name = "Cartão", .type = .credit, .closing_day = 5, .due_day = 12, .inactive = true });
    try std.testing.expect(card[3] == null);
    try equalText("5", card[7].?);
    try equalText("12", card[8].?);
    try equalText("1", card[11].?);
}

fn entry(n: u32, parent: ?u32, kind_of: kind.Type) Account {
    return .{ .id = fixture.id(n), .parent = if (parent) |p| fixture.id(p) else null, .name = "x", .type = kind_of, .sequence = n };
}

const roots = [_]Account{
    .{ .id = fixture.id(1), .parent = null, .name = "Ativos", .type = .asset, .sequence = 1 },
    entry(2, null, .liability),
    entry(3, null, .equity),
    entry(4, null, .income),
    entry(5, null, .expense),
};

test "the accounts without a parent are the five roots, and the others hang from them" {
    var accounts: [6]Account = undefined;
    @memcpy(accounts[0..5], &roots);
    accounts[5] = entry(6, 5, .expense);
    var chart = try assemblers.assemble(gpa, &accounts);
    defer chart.deinit();
    try equal(@as(usize, 6), chart.accounts.count());
    try equalText("Ativos", chart.get(fixture.id(1)).name);
    try equal(fixture.id(5), chart.get(fixture.id(6)).parent.?);
}

test "the roots must be one of each type" {
    try std.testing.expectError(error.BadRoots, assemblers.assemble(gpa, roots[0..4]));
    var twice: [6]Account = undefined;
    @memcpy(twice[0..5], &roots);
    twice[5] = entry(6, null, .asset);
    try std.testing.expectError(error.BadRoots, assemblers.assemble(gpa, &twice));
    twice[5] = entry(6, null, .bank);
    try std.testing.expectError(error.BadRoots, assemblers.assemble(gpa, &twice));
}
