// coverage: off
//! Reads a ledger whole, from the schema `finance`, into a `Replica`: the chart, the transactions with their legs, the
//! month closed, the budgets, the projects with their groups and items, and the rules; or only what a screen shows
//! (`part`): the chart, the month closed, the totals of its months and the transactions it lists.
//! How much was read is said in the log here, for both the modes that read the database.
//! Needs a live server: tested in `test/database.zig`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const shared = @import("application/ports/shared_ledger.zig");
const logger = @import("commons/logger.zig");
const persistence = @import("commons/persistence.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const MonthTotal = ledgers.MonthTotal;
const replicas = @import("domain/replication/replica.zig");
const Id = @import("domain/shared.zig").id.Id;
const texts = @import("infrastructure/persistence/cell_text.zig");
const rows = @import("infrastructure/persistence/finance_rows.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.persistence";

/// The cells of the first `width` columns of `row`.
fn cellsOf(comptime width: usize, row: persistence.Row) [width]?[]const u8 {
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
fn all(scratch: Allocator, conn: *persistence.Connection, key: []const u8, comptime Q: type) ![]const Q.Item {
    return every(scratch, conn, &.{key}, Q);
}

/// As `all`, for a list that takes more than the ledger.
fn every(scratch: Allocator, conn: *persistence.Connection, params: []const persistence.Param, comptime Q: type) ![]const Q.Item {
    var found: std.ArrayList(Q.Item) = .empty;
    var answered = try conn.query(Q.text, params);
    defer answered.finish();
    while (try answered.next()) |row| try found.append(scratch, try Q.mapped(scratch, cellsOf(Q.size, row)));
    return found.items;
}

/// The first column of the first row of `sql`, copied; null for none or `NULL`.
pub fn first(scratch: Allocator, conn: *persistence.Connection, sql: []const u8, params: []const persistence.Param) !?[]const u8 {
    var answered = try conn.query(sql, params);
    defer answered.finish();
    const row = try answered.next() orelse return null;
    const value = row.get(0) orelse return null;
    return try scratch.dupe(u8, value);
}

pub fn read(gpa: Allocator, scratch: Allocator, conn: *persistence.Connection, ledger: Id, key: []const u8) !replicas.Replica {
    var replica = try charted(gpa, scratch, conn, ledger, key);
    errdefer replica.deinit();
    const kept = &replica.ledger;
    try fill(scratch, conn, &.{key}, kept, .{ .transactions = rows.read_transactions, .splits = rows.read_splits });
    try budgeted(scratch, conn, key, kept);
    try projected(scratch, conn, key, kept);
    try ruled(scratch, conn, key, kept);
    logger.debug(module_name, "ledger read ({d} transactions)", .{kept.transactions.all().len});
    return replica;
}

/// The rules of the import, into `kept`.
fn ruled(scratch: Allocator, conn: *persistence.Connection, key: []const u8, kept: *Ledger) !void {
    const Rule = @import("domain/importing/rule.zig").Rule;
    for (try all(scratch, conn, key, Read(Rule, 6, rows.rule, rows.read_rules))) |rule| try kept.rules.put(rule);
}

/// The projects, their groups and items, into `kept`.
fn projected(scratch: Allocator, conn: *persistence.Connection, key: []const u8, kept: *Ledger) !void {
    const projects = @import("domain/projects/store.zig");
    for (try all(scratch, conn, key, Read(projects.Group, 2, rows.group, rows.read_groups))) |group| try kept.projects.putGroup(group);
    for (try all(scratch, conn, key, Read(rows.Kept, 4, rows.project, rows.read_projects))) |project| {
        try kept.projects.putProject(project.project);
        if (project.archived) |day| try kept.projects.archive(.{ .project = project.project.id, .on = day });
    }
    for (try all(scratch, conn, key, Read(projects.Item, 5, rows.item, rows.read_items))) |item| try kept.projects.putItem(item);
}

/// The budgets, into `kept`.
fn budgeted(scratch: Allocator, conn: *persistence.Connection, key: []const u8, kept: *Ledger) !void {
    const planned = try all(scratch, conn, key, Read(rows.Planned, 4, plannedOf, rows.read_budgets));
    for (try rows.budgetsOf(scratch, planned)) |budget| try kept.budgets.put(budget);
}

/// The ledger with its chart and its month closed, and nothing else yet.
fn charted(gpa: Allocator, scratch: Allocator, conn: *persistence.Connection, ledger: Id, key: []const u8) !replicas.Replica {
    const charts = @import("domain/ledger/chart.zig");
    const accounts = @import("infrastructure/persistence/account_row_mapper.zig");
    const chart_rows = try all(scratch, conn, key, Read(charts.Account, accounts.columns.len, accounts.map, rows.read_accounts));
    const assembler = @import("infrastructure/persistence/chart_assembler.zig");
    var replica = try replicas.Replica.init(gpa, ledger, try assembler.rootsOf(chart_rows));
    errdefer replica.deinit();
    for (chart_rows) |account| try replica.ledger.chart.put(account);
    if (try first(scratch, conn, rows.closed, &.{key})) |last| replica.ledger.closed = try texts.monthClosed(last);
    return replica;
}

/// The SQL of a list of transactions and that of their legs, both with the same parameters.
const Sources = struct { transactions: []const u8, splits: []const u8 };

/// The transactions of `from`, with their legs, into `kept`.
fn fill(scratch: Allocator, conn: *persistence.Connection, params: []const persistence.Param, kept: *Ledger, comptime from: Sources) !void {
    const model = @import("domain/ledger/transaction.zig");
    const headers = @import("infrastructure/persistence/transaction_row_mapper.zig");
    const found = try every(scratch, conn, params, Read(model.Transaction, headers.columns.len, headers.map, from.transactions));

    const splits = @import("infrastructure/persistence/split_row_mapper.zig");
    const legs = try every(scratch, conn, params, Read(splits.Split, splits.columns.len, splits.map, from.splits));
    const transactions = @import("infrastructure/persistence/transaction_assembler.zig");
    try transactions.assemble(scratch, &kept.transactions, found, legs);
}

/// Of which ledger, and what of it.
pub const Asked = struct { ledger: Id, key: []const u8, part: shared.Part };

/// What a screen shows: the chart, the month closed, and what the part says; a transaction listed comes whole.
pub fn part(gpa: Allocator, scratch: Allocator, conn: *persistence.Connection, asked: Asked) !replicas.Replica {
    var replica = try charted(gpa, scratch, conn, asked.ledger, asked.key);
    errdefer replica.deinit();
    const kept = &replica.ledger;
    if (asked.part.totals) |months| {
        const days = try daysOf(scratch, months.days());
        const params = [_]persistence.Param{ asked.key, days[0], days[1] };
        const totals = try every(scratch, conn, &params, Read(MonthTotal, rows.total_columns.len, rows.total, rows.read_totals));
        kept.totals = try replica.arena.allocator().dupe(MonthTotal, totals);
    }
    if (asked.part.budgets) try budgeted(scratch, conn, asked.key, kept);
    if (asked.part.projects) try projected(scratch, conn, asked.key, kept);
    if (asked.part.rules) try ruled(scratch, conn, asked.key, kept);
    switch (asked.part.listed) {
        .none => {},
        .account => |of| {
            var under: std.ArrayList(Id) = .empty;
            for (kept.chart.accounts.keys()) |id| {
                if (kept.chart.within(id, of.id)) try under.append(scratch, id);
            }
            const days = try daysOf(scratch, of.days);
            try fill(scratch, conn, &.{ asked.key, days[0], days[1], try rows.array(scratch, under.items) }, kept, listed(rows.of_accounts));
        },
        .installments => |range| {
            const days = try daysOf(scratch, range);
            try fill(scratch, conn, &.{ asked.key, days[0], days[1] }, kept, listed(rows.of_installments));
        },
        .days => |range| {
            const days = try daysOf(scratch, range);
            try fill(scratch, conn, &.{ asked.key, days[0], days[1] }, kept, listed(rows.of_days));
        },
        .items => |project| if (project) |id| {
            var buffer: [36]u8 = undefined;
            const one = @import("domain/shared.zig").id.text(id, &buffer);
            try fill(scratch, conn, &.{ asked.key, one }, kept, listed(rows.of_project));
        } else try fill(scratch, conn, &.{asked.key}, kept, listed(rows.of_items)),
        .one => |id| {
            var buffer: [36]u8 = undefined;
            const one = @import("domain/shared.zig").id.text(id, &buffer);
            try fill(scratch, conn, &.{ asked.key, one }, kept, listed(rows.of_one));
        },
        .money => |range| {
            const flows = @import("domain/reporting/cash_flow.zig");
            var accounts: std.ArrayList(Id) = .empty;
            for (kept.chart.accounts.keys()) |id| {
                if (flows.isMoney(kept, id)) try accounts.append(scratch, id);
            }
            const days = try daysOf(scratch, range);
            try fill(scratch, conn, &.{ asked.key, days[0], days[1], try rows.array(scratch, accounts.items) }, kept, listed(rows.of_accounts));
        },
    }
    const totals = if (kept.totals) |found| found.len else 0;
    logger.debug(module_name, "part read ({d} totals, {d} transactions)", .{ totals, kept.transactions.all().len });
    return replica;
}

/// The reading of the transactions of `found`, a select of their ids.
fn listed(comptime found: []const u8) Sources {
    return comptime .{ .transactions = rows.listedTransactions(found), .splits = rows.listedSplits(found) };
}

fn daysOf(scratch: Allocator, range: @import("domain/ledger/period.zig").Range) ![2][]const u8 {
    return .{ try texts.dayText(scratch, range.first), try texts.dayText(scratch, range.last) };
}

fn plannedOf(_: Allocator, cells: [4]?[]const u8) rows.Error!rows.Planned {
    return rows.planned(cells);
}
