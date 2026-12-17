//! The canonical state as events, one per living thing: what compaction writes, and reads back without the rules of
//! convergence. The same state gives the same events.
const std = @import("std");
const Allocator = std.mem.Allocator;

const events = @import("domain/replication/event.zig");
const Payload = events.Payload;
const replicas = @import("domain/replication/replica.zig");
const Replica = replicas.Replica;
const ids = @import("domain/shared/id.zig");

/// The payloads that rebuild `replica`, in order. `scratch` is an arena; the payloads borrow from it and the replica.
pub fn state(scratch: Allocator, replica: *const Replica) Allocator.Error![]const Payload {
    var result: std.ArrayList(Payload) = .empty;
    const chart = &replica.ledger.chart;
    const roots = try chart.rootIds(scratch);
    try result.append(scratch, .{ .ledger_created = .{ .roots = roots[0..5].* } });
    for (try chart.ordered(scratch, roots)) |id| try result.append(scratch, .{ .account_created = chart.get(id).* });
    try deletions(scratch, replica, &result);
    for (try replica.ledger.budgets.list(scratch)) |year| try result.append(scratch, .{ .budget_saved = replica.ledger.budgets.get(year) });
    try projects(scratch, replica, &result);
    for (replica.ledger.rules.map.values()) |rule| try result.append(scratch, .{ .rule_saved = rule });
    for (replica.ledger.transactions.all()) |transaction| try result.append(scratch, .{ .transaction_written = transaction });
    for (replica.held.all()) |transaction| try result.append(scratch, .{ .transaction_held = transaction });
    try result.append(scratch, .{ .ledger_closed = .{ .period = replica.ledger.closed, .seen = try replica.versions(scratch) } });
    return result.items;
}

/// Groups, then projects, then their items.
fn projects(scratch: Allocator, replica: *const Replica, into: *std.ArrayList(Payload)) Allocator.Error!void {
    const store = &replica.ledger.projects;
    for (store.groups.values()) |group| try into.append(scratch, .{ .group_saved = group });
    for (store.projects.values()) |project| try into.append(scratch, .{ .project_saved = project });
    for (store.items.values()) |item| try into.append(scratch, .{ .item_saved = item });
    for (store.archived.keys(), store.archived.values()) |project, on| {
        try into.append(scratch, .{ .project_archived = .{ .project = project, .on = on } });
    }
}

/// Accounts and transactions deleted: what was deleted keeps winning over writings that arrive late.
fn deletions(scratch: Allocator, replica: *const Replica, into: *std.ArrayList(Payload)) Allocator.Error!void {
    for (replica.deleted.keys()) |id| {
        if (replica.redirects.get(id)) |target| {
            try into.append(scratch, .{ .account_deleted = .{ .account = id, .rebase = target } });
        } else {
            try into.append(scratch, .{ .transaction_deleted = .{ .id = id } });
        }
    }
}

/// A replica rebuilt from `payloads`, as they were.
pub fn restore(gpa: Allocator, ledger: ids.Id, payloads: []const Payload) (error{NoLedger} || Allocator.Error)!Replica {
    if (payloads.len == 0 or payloads[0] != .ledger_created) return error.NoLedger;
    var replica: Replica = try .init(gpa, ledger, payloads[0].ledger_created.roots);
    errdefer replica.deinit();
    for (payloads[1..]) |payload| try put(&replica, payload);
    return replica;
}

fn put(replica: *Replica, payload: Payload) Allocator.Error!void {
    switch (payload) {
        .account_created, .account_changed => |account| try replica.ledger.chart.put(account),
        .account_deleted => |spec| {
            try replica.remember(&replica.deleted, spec.account);
            if (spec.rebase) |into| try replica.redirects.put(replica.arena.allocator(), spec.account, into);
        },
        .transaction_written => |transaction| try replica.ledger.transactions.put(transaction),
        .transaction_deleted => |spec| try replica.remember(&replica.deleted, spec.id),
        .transaction_held => |transaction| try replica.held.put(transaction),
        .budget_saved => |budget| try replica.ledger.budgets.put(budget),
        .ledger_closed => |spec| {
            replica.ledger.close(spec.period);
            for (spec.seen) |entry| try replica.seen.put(replica.arena.allocator(), entry.device, entry.hlc);
        },
        else => try putNamed(replica, payload),
    }
}

fn putNamed(replica: *Replica, payload: Payload) Allocator.Error!void {
    switch (payload) {
        .project_saved => |project| try replica.ledger.projects.putProject(project),
        .group_saved => |group| try replica.ledger.projects.putGroup(group),
        .item_saved => |item| try replica.ledger.projects.putItem(item),
        .project_archived => |archiving| try replica.ledger.projects.archive(archiving),
        .rule_saved => |rule| try replica.ledger.rules.put(rule),
        .rule_deleted => |spec| try replica.remember(&replica.deleted, spec.id),
        // What else there is leaves nothing to keep.
        else => {},
    }
}
