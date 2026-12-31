//! The types of `importing/review/targets`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const search_of = @import("domain/importing/review/targets/search.zig");
const ledgers = @import("domain/ledger.zig");
const Ledger = ledgers.Ledger;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;

/// An installment whole (`item` null) or an item of it.
pub const Target = struct {
    purchase: Id,
    installment: u16,
    item: ?[]const u8 = null,
    /// The day the leg paid counts.
    day: date.Date,

    pub const same = search_of.same;
};

/// The search for the targets of `credit`, a value that came into `account`.
pub const Draft = struct {
    ledger: *const Ledger,
    a: Allocator,
    account: Id,
    credit: money.Money,
    found: std.ArrayList(Target) = .empty,
};
