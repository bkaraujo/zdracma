//! The types of `ledger/shared`. The functions are in the other files of the directory; a type names the ones that are
//! its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const shared_ledger = @import("application/ledger/shared/shared_ledger.zig");
const date = @import("commons/time.zig").date;
const events = @import("domain/replication.zig").event;
const replicas = @import("domain/replication.zig").replica;
const Id = @import("domain/shared.zig").id.Id;

/// The ledger and the version it was read at.
pub const Loaded = struct { replica: replicas.Replica, version: u64 };

/// What a screen shows of a ledger, and so all that is read of it, besides the chart and the month closed.
pub const Part = struct {
    /// The totals of these months, and of each account the last one before them (`Ledger.totals`).
    totals: ?date.Months = null,
    /// The transactions, each with all its legs.
    listed: Listed = .none,
    /// Whether the budgets come too.
    budgets: bool = false,
    /// Whether the projects come too, with their groups and items.
    projects: bool = false,
    /// Whether the rules of the import come too.
    rules: bool = false,
};

/// Which transactions of a ledger to read.
pub const Listed = union(enum) {
    none,
    /// Those with a leg of the account, or of one under it, in the days.
    account: struct { id: Id, days: date.Range },
    /// The purchases in installments that have one in the days.
    installments: date.Range,
    /// Those with a leg in the days.
    days: date.Range,
    /// Those with a leg of an account of money (bank or cash) in the days.
    money: date.Range,
    /// Those with a leg on an item of the project; without one, of any project.
    items: ?Id,
    /// The one of this id, if there is.
    one: Id,
};

/// The ledgers as the adapter gives them: `context` is the adapter's and goes back to it in each call.
pub const SharedLedger = struct {
    context: *anyopaque,
    load_fn: *const fn (*anyopaque, Allocator, Id) anyerror!Loaded,
    part_fn: *const fn (*anyopaque, Allocator, Id, Part) anyerror!Loaded,
    keep_fn: *const fn (*anyopaque, Allocator, *const replicas.Replica, []const events.Payload, u64) anyerror!u64,

    pub const load = shared_ledger.load;
    pub const loadPart = shared_ledger.loadPart;
    pub const keep = shared_ledger.keep;
};
