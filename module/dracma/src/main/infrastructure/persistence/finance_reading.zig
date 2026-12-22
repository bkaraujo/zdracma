// imports: 15
//! Reads the ledger chosen in the standalone mode whole, from the schema `finance`, into a `Replica`: the chart, the
//! transactions with their legs, the month closed, the budgets, the projects with their groups and items, and the rules.
//! Needs a live server: tested in `test/database.zig`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const pg = @import("commons/persistence/driver/postgresql.zig");
const replicas = @import("domain/replication/replica.zig");
const Id = @import("domain/shared/id.zig").Id;
const rows = @import("infrastructure/persistence/finance_rows.zig");

/// The cells of the first `width` columns of `row`.
fn cellsOf(comptime width: usize, row: pg.Row) [width]?[]const u8 {
    var cells: [width]?[]const u8 = undefined;
    for (&cells, 0..) |*cell, at| cell.* = row.get(at);
    return cells;
}

/// A list read: its SQL, and how the first `width` cells of a row make a `T`.
fn Read(comptime T: type, comptime width: usize, comptime map: fn (Allocator, [width]?[]const u8) rows.Error!T, comptime sql: []const u8) type {
    return struct {
        const Item = T;
        const size = width;
        const mapped = map;
        const text = sql;
    };
}

/// Every row of the list `Q` of the ledger `key`, into `scratch`.
// coverage: off
fn all(scratch: Allocator, conn: *pg.Connection, key: []const u8, comptime Q: type) ![]const Q.Item {
    var found: std.ArrayList(Q.Item) = .empty;
    var answered = try conn.query(Q.text, &.{key});
    defer answered.finish();
    while (try answered.next()) |row| try found.append(scratch, try Q.mapped(scratch, cellsOf(Q.size, row)));
    return found.items;
}

/// The first column of the first row of `sql`, copied; null for none or `NULL`.
// coverage: off
pub fn first(scratch: Allocator, conn: *pg.Connection, sql: []const u8, params: []const pg.Param) !?[]const u8 {
    var answered = try conn.query(sql, params);
    defer answered.finish();
    const row = try answered.next() orelse return null;
    const value = row.get(0) orelse return null;
    return try scratch.dupe(u8, value);
}

// coverage: off
pub fn read(gpa: Allocator, scratch: Allocator, conn: *pg.Connection, ledger: Id, key: []const u8) !replicas.Replica {
    const charts = @import("domain/ledger/chart.zig");
    const accounts = @import("infrastructure/persistence/account_row_mapper.zig");
    const chart_rows = try all(scratch, conn, key, Read(charts.Account, accounts.columns.len, accounts.map, rows.read_accounts));
    const assembler = @import("infrastructure/persistence/chart_assembler.zig");
    var replica = try replicas.Replica.init(gpa, ledger, try assembler.rootsOf(chart_rows));
    errdefer replica.deinit();
    const kept = &replica.ledger;
    for (chart_rows) |account| try kept.chart.put(account);

    const model = @import("domain/ledger/transaction.zig");
    const headers = @import("infrastructure/persistence/transaction_row_mapper.zig");
    const found = try all(scratch, conn, key, Read(model.Transaction, headers.columns.len, headers.map, rows.read_transactions));

    const splits = @import("infrastructure/persistence/split_row_mapper.zig");
    const legs = try all(scratch, conn, key, Read(splits.Split, splits.columns.len, splits.map, rows.read_splits));
    const transactions = @import("infrastructure/persistence/transaction_assembler.zig");
    try transactions.assemble(scratch, &kept.transactions, found, legs);

    const date = @import("domain/shared/date.zig");
    if (try first(scratch, conn, rows.closed, &.{key})) |day| {
        const texts = @import("infrastructure/persistence/cell_text.zig");
        kept.closed = date.monthOf(try texts.day(day));
    }
    const planned = try all(scratch, conn, key, Read(rows.Planned, 4, plannedOf, rows.read_budgets));
    for (try rows.budgetsOf(scratch, planned)) |budget| try kept.budgets.put(budget);

    const projects = @import("domain/projects/store.zig");
    for (try all(scratch, conn, key, Read(projects.Group, 2, rows.group, rows.read_groups))) |group| try kept.projects.putGroup(group);
    for (try all(scratch, conn, key, Read(rows.Kept, 4, rows.project, rows.read_projects))) |project| {
        try kept.projects.putProject(project.project);
        if (project.archived) |day| try kept.projects.archive(.{ .project = project.project.id, .on = day });
    }
    for (try all(scratch, conn, key, Read(projects.Item, 5, rows.item, rows.read_items))) |item| try kept.projects.putItem(item);
    for (try all(scratch, conn, key, Read(@import("domain/importing/rule.zig").Rule, 4, rows.rule, rows.read_rules))) |rule| try kept.rules.put(rule);
    return replica;
}

// coverage: off
fn plannedOf(_: Allocator, cells: [4]?[]const u8) rows.Error!rows.Planned {
    return rows.planned(cells);
}
