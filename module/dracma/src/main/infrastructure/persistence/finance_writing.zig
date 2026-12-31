//! Keeps a change of the ledger chosen in the standalone mode: for each event, the entity it touched is written as it is
//! now in the ledger in memory (applied already), or removed when it is gone. Runs inside the transaction the caller
//! opened. The totals by month of every account whose legs changed, before or after, are taken again once, at the end.
//! Needs a live server: tested in `test/database.zig`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const persistence = @import("commons/persistence.zig");
const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");
const Replica = replicas.Replica;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const texts = @import("infrastructure/persistence/cell_text.zig");
const rows = @import("infrastructure/persistence/finance_rows.zig");

/// The accounts whose legs changed.
const Moved = std.array_hash_map.Auto(Id, void);

/// What every write needs: the connection, the ledger in memory and its id in text, a scratch arena, and where the
/// accounts moved are noted.
const At = struct { scratch: Allocator, conn: *persistence.Connection, replica: *const Replica, key: []const u8, moved: *Moved };

// coverage: off
pub fn write(scratch: Allocator, conn: *persistence.Connection, replica: *const Replica, payloads: []const events.Payload) !void {
    var buffer: [36]u8 = undefined;
    var moved: Moved = .empty;
    const at: At = .{ .scratch = scratch, .conn = conn, .replica = replica, .key = ids.text(replica.ledger.id, &buffer), .moved = &moved };
    for (payloads) |payload| try one(at, payload);
    if (moved.count() == 0) return;
    const accounts = try rows.array(scratch, moved.keys());
    try conn.exec(rows.clear_totals, &.{ at.key, accounts });
    try conn.exec(rows.sum_totals, &.{ at.key, accounts });
}

// coverage: off
fn one(at: At, payload: events.Payload) !void {
    switch (payload) {
        .ledger_created, .transaction_held => {},
        .account_created, .account_changed => |account| try accountOf(at, account.id),
        .account_frozen => |spec| try accountOf(at, spec.id),
        .account_deleted => try deletion(at),
        .transaction_written => |transaction| try transactionOf(at, transaction.id),
        .transaction_deleted => |spec| try transactionOf(at, spec.id),
        .conflict_discarded => |spec| try transactionOf(at, spec.id),
        .ledger_closed => try closing(at),
        .budget_saved => |budget| try budgetOf(at, budget.year),
        .project_saved => |project| try projectOf(at, project.id),
        .project_archived => |archiving| try projectOf(at, archiving.project),
        .project_deleted => |spec| try removed(at, rows.delete_project, spec.id),
        .group_saved => |group| try groupOf(at, group.id),
        .group_deleted => |spec| try removed(at, rows.delete_group, spec.id),
        .item_saved => |item| try itemOf(at, item.id),
        .item_deleted => |spec| try removed(at, rows.delete_item, spec.id),
        .rule_saved => |rule| try ruleOf(at, rule.id),
        .rule_deleted => |spec| try removed(at, rows.delete_rule, spec.id),
    }
}

// coverage: off
fn text(at: At, id: Id) ![]const u8 {
    var buffer: [36]u8 = undefined;
    return at.scratch.dupe(u8, ids.text(id, &buffer));
}

// coverage: off
fn removed(at: At, comptime sql: []const u8, id: Id) !void {
    try at.conn.exec(sql, &.{ at.key, try text(at, id) });
}

// coverage: off
fn accountOf(at: At, id: Id) !void {
    const account = at.replica.ledger.chart.find(id) orelse return;

    const accounts = @import("infrastructure/persistence/account_row_mapper.zig");
    var params = try accounts.values(at.scratch, account.*);
    params[1] = at.key;
    try at.conn.exec(rows.upsert_account, &params);
}

/// The transaction as it is now, its legs written again; gone, removed; held (a conflict), as it was.
// coverage: off
fn transactionOf(at: At, id: Id) !void {
    const conn = at.conn;
    const found = at.replica.ledger.transactions.find(id) orelse {
        if (at.replica.held.find(id) != null) return;
        try clearLegs(at, try text(at, id));
        try removed(at, rows.delete_transaction, id);
        return;
    };

    const headers = @import("infrastructure/persistence/transaction_row_mapper.zig");
    const header = try headers.values(at.scratch, found.*);
    var first: [7]persistence.Param = undefined;
    first[0] = at.key;
    @memcpy(first[1..], header[0..6]);
    try conn.exec(rows.upsert_transaction, &first);
    const key = try text(at, id);
    try clearLegs(at, key);
    const assembler = @import("infrastructure/persistence/transaction_assembler.zig");

    const splits = @import("infrastructure/persistence/split_row_mapper.zig");
    for (try assembler.splitsOf(at.scratch, found.*)) |split| {
        const values = try splits.values(at.scratch, split);
        var params: [12]persistence.Param = undefined;
        params[0] = at.key;
        @memcpy(params[1..], values[0..11]);
        try conn.exec(rows.insert_split, &params);
        try at.moved.put(at.scratch, split.leg.account, {});
    }
}

/// Takes out the legs of the transaction `key`, their accounts noted.
// coverage: off
fn clearLegs(at: At, key: []const u8) !void {
    var answered = try at.conn.query(rows.clear_splits, &.{ at.key, key });
    defer answered.finish();
    while (try answered.next()) |row| try at.moved.put(at.scratch, try rows.id(row.get(0)), {});
}

// coverage: off
fn closing(at: At) !void {
    const month = at.replica.ledger.closed;

    const date = @import("domain/shared.zig").date;
    const day = if (month) |found| try texts.dayText(at.scratch, date.last(found)) else null;
    try at.conn.exec(rows.close, &.{ at.key, day });
}

/// The budget of `year` as it is now: none when it has no item.
// coverage: off
fn budgetOf(at: At, year: u16) !void {
    const conn = at.conn;
    const number = try std.fmt.allocPrint(at.scratch, "{d}", .{year});
    try conn.exec(rows.clear_budget, &.{ at.key, number });
    const budget = at.replica.ledger.budgets.get(year);
    if (budget.items.len == 0) return;
    try conn.exec(rows.insert_budget, &.{ at.key, number });
    for (budget.items) |item| {
        const month = try std.fmt.allocPrint(at.scratch, "{d}", .{item.month});
        const amount = try texts.centsText(at.scratch, item.amount.cents);
        try conn.exec(rows.insert_budget_item, &.{ at.key, number, try text(at, item.account), month, amount });
    }
}

// coverage: off
fn projectOf(at: At, id: Id) !void {
    const conn = at.conn;
    const store = &at.replica.ledger.projects;
    const project = store.projects.get(id) orelse return removed(at, rows.delete_project, id);
    const key = try text(at, id);
    try conn.exec(rows.upsert_project, &.{ at.key, key, project.name });
    try conn.exec(rows.clear_membership, &.{ at.key, key });
    if (project.group) |group| try conn.exec(rows.insert_membership, &.{ at.key, key, try text(at, group) });
    const day = if (store.archived.get(id)) |on| try texts.dayText(at.scratch, on) else null;
    try conn.exec(rows.archive_project, &.{ at.key, key, day });
}

// coverage: off
fn groupOf(at: At, id: Id) !void {
    const group = at.replica.ledger.projects.groups.get(id) orelse return removed(at, rows.delete_group, id);
    try at.conn.exec(rows.upsert_group, &.{ at.key, try text(at, id), group.name });
}

// coverage: off
fn itemOf(at: At, id: Id) !void {
    const item = at.replica.ledger.projects.items.get(id) orelse return removed(at, rows.delete_item, id);
    const amount = try texts.centsText(at.scratch, item.expected.cents);
    const params = [_]persistence.Param{ at.key, try text(at, id), try text(at, item.project), try text(at, item.account), item.description, amount };
    try at.conn.exec(rows.upsert_item, &params);
}

// coverage: off
fn ruleOf(at: At, id: Id) !void {
    const rule = at.replica.ledger.rules.map.get(id) orelse return removed(at, rows.delete_rule, id);
    const uses = try std.fmt.allocPrint(at.scratch, "{d}", .{rule.uses});
    const category = if (rule.category) |account| try text(at, account) else null;
    const params = [_]persistence.Param{ at.key, try text(at, id), rule.prefix, category, uses, rule.description, rule.note };
    try at.conn.exec(rows.upsert_rule, &params);
}

/// An account removed (and the accounts under it): the legs it moved, the budgets, its items and rules, then the
/// accounts themselves, as the ledger in memory has them now.
// coverage: off
fn deletion(at: At) !void {
    const ledger = &at.replica.ledger;
    const kept = try rows.array(at.scratch, ledger.chart.accounts.keys());
    var touched: std.ArrayList(Id) = .empty;
    {
        var answered = try at.conn.query(rows.touched, &.{ at.key, kept });
        defer answered.finish();
        while (try answered.next()) |row| try touched.append(at.scratch, try rows.id(row.get(0)));
    }
    for (touched.items) |id| try transactionOf(at, id);
    var years: std.ArrayList(u16) = .empty;
    {
        var answered = try at.conn.query(rows.budget_years, &.{at.key});
        defer answered.finish();
        while (try answered.next()) |row| try years.append(at.scratch, try texts.whole(u16, row.get(0) orelse return error.BadRow));
    }
    for (ledger.budgets.years.keys()) |year| try years.append(at.scratch, year);
    for (years.items) |year| try budgetOf(at, year);
    try at.conn.exec(rows.prune_items, &.{ at.key, try rows.array(at.scratch, ledger.projects.items.keys()) });
    try at.conn.exec(rows.prune_rules, &.{ at.key, try rows.array(at.scratch, ledger.rules.map.keys()) });
    try at.conn.exec(rows.release_rules, &.{ at.key, kept });
    try at.conn.exec(rows.prune_accounts, &.{ at.key, kept });
}
