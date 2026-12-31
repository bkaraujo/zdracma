//! Every change of a ledger is an event; its state is the reduction of them. An event carries the whole entity.
//! The tags are the format on disk: never reuse one.
const std = @import("std");

const date = @import("commons/time.zig").date;
const budgets = @import("domain/budget/budget.zig");
const rules = @import("domain/importing/rule.zig");
const chart_edit = @import("domain/ledger.zig").chart.edit;
const charts = @import("domain/ledger.zig").chart;
const removal = @import("domain/ledger.zig").chart.removal;
const model = @import("domain/ledger/transaction.zig");
const projects = @import("domain/projects/store.zig");
const hlcs = @import("domain/replication/hlc.zig");
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// Which event it is, of which ledger, the device that made it and its stamp.
pub const Header = struct { id: Id, ledger: Id, device: Id, hlc: hlcs.Hlc };

/// The latest stamp known of a device.
pub const Seen = struct { device: Id, hlc: u64 };

/// The month closed, and what the device knew when closing it.
pub const Closing = struct { period: ?date.YearMonth, seen: []const Seen = &.{} };

/// What the event does. The numbers are the tags on disk.
pub const Payload = union(enum(u8)) {
    ledger_created: struct { roots: [5]Id } = 1,
    account_created: charts.Account = 2,
    account_changed: charts.Account = 3,
    account_frozen: chart_edit.Inactivation = 4,
    account_deleted: removal.Deletion = 5,
    transaction_written: model.Transaction = 6,
    transaction_deleted: struct { id: Id } = 7,
    ledger_closed: Closing = 8,
    budget_saved: budgets.Budget = 9,
    project_saved: projects.Project = 10,
    project_deleted: struct { id: Id } = 11,
    group_saved: projects.Group = 12,
    group_deleted: struct { id: Id } = 13,
    item_saved: projects.Item = 14,
    item_deleted: struct { id: Id } = 15,
    rule_saved: rules.Rule = 17,
    rule_deleted: struct { id: Id } = 18,
    project_archived: projects.Archiving = 19,
    /// Takes a transaction out of the queue of conflicts; what the ledger has of it stays.
    conflict_discarded: struct { id: Id } = 20,
    /// Only in snapshots: a transaction held in the queue of conflicts.
    transaction_held: model.Transaction = 30,
};

/// A change of a ledger, and where it came from.
pub const Event = struct {
    header: Header,
    payload: Payload,

    /// The total order of the events: stamp, device and id.
    pub fn before(_: void, a: Event, b: Event) bool {
        return Key.of(a.header).order(.of(b.header)) == .lt;
    }
};

/// The place of an event in the total order; the default is the start, before any event.
pub const Key = struct {
    hlc: u64 = 0,
    device: Id = @splat(0),
    id: Id = @splat(0),

    pub fn of(header: Header) Key {
        return .{ .hlc = header.hlc.value(), .device = header.device, .id = header.id };
    }

    pub fn order(self: Key, other: Key) std.math.Order {
        const stamps = std.math.order(self.hlc, other.hlc);
        if (stamps != .eq) return stamps;
        const devices = std.mem.order(u8, &self.device, &other.device);
        return if (devices != .eq) devices else std.mem.order(u8, &self.id, &other.id);
    }
};
