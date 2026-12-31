//! Driven port: a ledger shared by the clients of the server, with its version. `load` reads it whole and says its
//! version; `loadPart` reads only what a screen shows, never to be changed nor kept; `keep` keeps what a
//! change did to it, only while the ledger is still at the version the change was made on,
//! and answers the next one. A change made on an older version is `error.Conflict`: someone kept another first.
const std = @import("std");
const Allocator = std.mem.Allocator;

const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");
const Id = @import("domain/shared.zig").id.Id;
const date = @import("domain/shared.zig").date;

/// The ledger and the version it was read at.
pub const Loaded = struct { replica: replicas.Replica, version: u64 };

/// What a screen shows of a ledger, and so all that is read of it, besides the chart and the month closed.
pub const Part = struct {
    /// The totals of these months, and of each account the last one before them (`Ledger.totals`).
    totals: ?Months = null,
    /// The transactions, each with all its legs.
    listed: Listed = .none,
    /// Whether the budgets come too.
    budgets: bool = false,
    /// Whether the projects come too, with their groups and items.
    projects: bool = false,
    /// Whether the rules of the import come too.
    rules: bool = false,
};

/// Both ends in.
pub const Months = struct {
    first: date.YearMonth,
    last: date.YearMonth,

    pub fn ofYear(year: u16) Months {
        return .{ .first = .{ .year = year, .month = 1 }, .last = .{ .year = year, .month = 12 } };
    }

    pub fn days(self: Months) Range {
        return .{ .first = date.first(self.first), .last = date.last(self.last) };
    }
};

/// Which transactions of a ledger to read.
pub const Listed = union(enum) {
    none,
    /// Those with a leg of the account, or of one under it, in the days.
    account: struct { id: Id, days: Range },
    /// The purchases in installments that have one in the days.
    installments: Range,
    /// Those with a leg in the days.
    days: Range,
    /// Those with a leg of an account of money (bank or cash) in the days.
    money: Range,
    /// Those with a leg on an item of the project; without one, of any project.
    items: ?Id,
    /// The one of this id, if there is.
    one: Id,
};
const Range = @import("domain/ledger/period.zig").Range;

/// The ledgers as the adapter gives them: `context` is the adapter's and goes back to it in each call.
pub const SharedLedger = struct {
    context: *anyopaque,
    load_fn: *const fn (*anyopaque, Allocator, Id) anyerror!Loaded,
    part_fn: *const fn (*anyopaque, Allocator, Id, Part) anyerror!Loaded,
    keep_fn: *const fn (*anyopaque, Allocator, *const replicas.Replica, []const events.Payload, u64) anyerror!u64,

    pub fn load(self: SharedLedger, gpa: Allocator, id: Id) !Loaded {
        return self.load_fn(self.context, gpa, id);
    }

    /// The chart, the month closed and what `part` says, and nothing else.
    pub fn loadPart(self: SharedLedger, gpa: Allocator, id: Id, part: Part) !Loaded {
        return self.part_fn(self.context, gpa, id, part);
    }

    /// Keeps what `payloads` changed in `replica`, which already has them applied, made on `version`; the version now.
    pub fn keep(self: SharedLedger, scratch: Allocator, replica: *const replicas.Replica, payloads: []const events.Payload, version: u64) !u64 {
        return self.keep_fn(self.context, scratch, replica, payloads, version);
    }
};
