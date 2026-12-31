//! The methods of `Chart` that write: how it begins and ends, and what it keeps of an account.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("domain/ledger/chart/types.zig");
const Account = types.Account;
const Chart = types.Chart;
const kind = @import("domain/ledger/kind.zig");
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

pub fn init(gpa: Allocator, roots: [5]Id) Allocator.Error!Chart {
    var chart: Chart = .{ .arena = .init(gpa) };
    errdefer chart.deinit();
    for (roots, kind.roots) |id, root_type| {
        try chart.put(.{ .id = id, .parent = null, .name = kind.code(root_type), .type = root_type });
    }
    return chart;
}

pub fn deinit(self: *Chart) void {
    self.arena.deinit();
}

/// Writes an account, new or not; the sequence of a new one is the next. One written once under itself, straight or
/// through others, would keep the walks up the tree from ever ending: it hangs from its root instead.
pub fn put(self: *Chart, account: Account) Allocator.Error!void {
    var written = account;
    written.name = try self.arena.allocator().dupe(u8, account.name);
    if (loops(self, account)) written.parent = rootFor(self, account.type);
    written.sequence = if (self.find(account.id)) |stored| stored.sequence else given(self, account.sequence);
    try self.accounts.put(self.arena.allocator(), account.id, written);
}

pub fn remove(self: *Chart, id: Id) void {
    _ = self.accounts.orderedRemove(id);
}

/// Whether the parents of `account` come back to it. What is in the chart never does.
fn loops(self: *const Chart, account: Account) bool {
    var above = account.parent;
    while (above) |id| {
        if (ids.eql(id, account.id)) return true;
        above = (self.find(id) orelse return false).parent;
    }
    return false;
}

/// The root of an accounting type; of an account of money, that of the cards or of what is held.
fn rootFor(self: *const Chart, t: kind.Type) ?Id {
    const wanted: kind.Type = if (kind.flags(t).nature == .accounting) t else if (t == .credit) .liability else .asset;
    for (self.accounts.values()) |account| {
        if (account.parent == null and account.type == wanted) return account.id;
    }
    return null;
}

/// A sequence already given stays, as when restoring.
fn given(self: *const Chart, sequence: u32) u32 {
    return if (sequence != 0) sequence else nextSequence(self);
}

fn nextSequence(self: *const Chart) u32 {
    var greatest: u32 = 0;
    for (self.accounts.values()) |account| greatest = @max(greatest, account.sequence);
    if (greatest < std.math.maxInt(u32)) return greatest + 1;
    // The last number is taken, as a client could once make it: the first one free.
    var free: u32 = 1;
    while (taken(self, free)) free += 1;
    return free;
}

fn taken(self: *const Chart, sequence: u32) bool {
    for (self.accounts.values()) |account| {
        if (account.sequence == sequence) return true;
    }
    return false;
}
