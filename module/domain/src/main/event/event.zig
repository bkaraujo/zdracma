//! Every change of a ledger is an event; its state is the reduction of them. An event carries the whole entity.
//! The tags are the format on disk: never reuse one.
const std = @import("std");

const charts = @import("accounting/chart.zig");
const chart_edit = @import("accounting/chart_edit.zig");
const removal = @import("accounting/removal.zig");
const model = @import("accounting/transaction.zig");
const budgets = @import("budget/budget.zig");
const date = @import("date.zig");
const hlcs = @import("event/hlc.zig");
const ids = @import("id.zig");
const Id = ids.Id;
const rules = @import("importing/rule.zig");
const projects = @import("project/store.zig");

pub const Header = struct { id: Id, ledger: Id, device: Id, hlc: hlcs.Hlc };

/// The latest stamp known of a device.
pub const Seen = struct { device: Id, hlc: u64 };

/// The month closed, and what the device knew when closing it.
pub const Closing = struct { period: ?date.YearMonth, seen: []const Seen = &.{} };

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
    /// Only in snapshots: a transaction held in the queue of conflicts.
    transaction_held: model.Transaction = 30,
};

pub const Event = struct {
    header: Header,
    payload: Payload,

    /// The total order of the events: stamp, device and id.
    pub fn before(_: void, a: Event, b: Event) bool {
        return Key.of(a.header).order(.of(b.header)) == .lt;
    }
};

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
