//! The state of a ledger is the reduction of its events in their total order, repeated ones once.
const std = @import("std");
const Allocator = std.mem.Allocator;

const events = @import("domain/replication/event.zig");
const Event = events.Event;
const replicas = @import("domain/replication/replica.zig");
const Replica = replicas.Replica;

/// `.stale`: the event is before what was applied, so the state has to be reduced again.
pub const Received = enum { applied, repeated, foreign, stale };

/// Applies one event that comes after what was applied. `scratch` is an arena.
pub fn receive(replica: *Replica, scratch: Allocator, event: Event) Allocator.Error!Received {
    if (!std.mem.eql(u8, &event.header.ledger, &replica.ledger.id)) return .foreign;
    if (replica.applied.contains(event.header.id)) return .repeated;
    if (events.Key.of(event.header).order(replica.last) == .lt) return .stale;
    try apply(replica, scratch, event);
    return .applied;
}

pub fn apply(replica: *Replica, scratch: Allocator, event: Event) Allocator.Error!void {
    const accounts = @import("domain/replication/apply_accounts.zig");

    const transactions = @import("domain/replication/apply_transactions.zig");

    const projects = @import("domain/replication/apply_projects.zig");
    switch (event.payload) {
        .ledger_created => {},
        .account_created => |account| try accounts.created(replica, account),
        .account_changed => |account| try accounts.changed(replica, account),
        .account_frozen => |spec| try accounts.frozen(replica, spec),
        .account_deleted => |spec| try accounts.deleted(replica, scratch, spec),
        .transaction_written => |transaction| try transactions.written(replica, scratch, event.header, transaction),
        .transaction_deleted => |spec| try transactions.deleted(replica, spec.id),
        .conflict_discarded => |spec| transactions.discarded(replica, spec.id),
        .rule_saved => |rule| try accounts.ruled(replica, rule),
        .rule_deleted => |spec| try accounts.ruleDeleted(replica, spec.id),
        .ledger_closed => |spec| try transactions.closed(replica, scratch, spec),
        .transaction_held => |transaction| try replica.held.put(transaction),
        .budget_saved => |budget| try accounts.budgeted(replica, scratch, budget),
        .project_saved, .project_deleted, .group_saved, .group_deleted, .item_saved, .item_deleted, .project_archived => {
            try projects.apply(replica, scratch, event.payload);
        },
    }
    try replica.record(event.header);
}

/// The state of all of `list`, in any order; one of them has to create the ledger.
pub fn reduce(gpa: Allocator, list: []const Event) (error{NoLedger} || Allocator.Error)!Replica {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const sorted = try arena.allocator().dupe(Event, list);
    std.mem.sort(Event, sorted, {}, Event.before);
    var replica = try begin(gpa, sorted);
    errdefer replica.deinit();
    for (sorted) |event| _ = try receive(&replica, arena.allocator(), event);
    return replica;
}

fn begin(gpa: Allocator, sorted: []const Event) (error{NoLedger} || Allocator.Error)!Replica {
    for (sorted) |event| {
        switch (event.payload) {
            .ledger_created => |spec| return Replica.init(gpa, event.header.ledger, spec.roots),
            else => {},
        }
    }
    return error.NoLedger;
}
