//! The methods of `Chart` that read: the walks up and down the tree.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("domain/ledger/chart/types.zig");
const Account = types.Account;
const Chart = types.Chart;
const kind = @import("domain/ledger/kind.zig");
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

pub fn find(self: *const Chart, id: Id) ?*const Account {
    return self.accounts.getPtr(id);
}

/// An account known to be in the chart, as the ids the chart itself answers.
// unwraps: 1
pub fn get(self: *const Chart, id: Id) *const Account {
    return self.accounts.getPtr(id).?;
}

pub fn parentOf(self: *const Chart, account: *const Account) ?*const Account {
    const parent = account.parent orelse return null;
    return self.find(parent);
}

/// The type itself, or for a financial account the one of its parent.
pub fn accounting(self: *const Chart, account: *const Account) kind.Type {
    var current = account;
    while (kind.flags(current.type).nature == .finance) current = self.parentOf(current) orelse break;
    return current.type;
}

/// The root the account hangs from, or itself.
pub fn rootOf(self: *const Chart, account: *const Account) *const Account {
    var current = account;
    while (self.parentOf(current)) |parent| current = parent;
    return current;
}

/// How many levels the account is under its root; a root is at 0.
pub fn depth(self: *const Chart, account: *const Account) usize {
    var levels: usize = 0;
    var current = account;
    while (self.parentOf(current)) |parent| : (levels += 1) current = parent;
    return levels;
}

/// Whether the user may pick the account for an entry: only one of the last level, the third counting the root.
pub fn pickable(self: *const Chart, account: *const Account) bool {
    return self.depth(account) == types.depth_max;
}

/// The account of first level it is or hangs from; a root has none.
pub fn group(self: *const Chart, account: *const Account) ?*const Account {
    var current = account;
    var parent = self.parentOf(current) orelse return null;
    while (self.parentOf(parent)) |above| {
        current = parent;
        parent = above;
    }
    return current;
}

pub fn within(self: *const Chart, account: Id, scope: Id) bool {
    var current = self.find(account);
    while (current) |found| {
        if (ids.eql(found.id, scope)) return true;
        current = self.parentOf(found);
    }
    return false;
}

/// Inactive, itself or an ancestor.
pub fn frozen(self: *const Chart, account: Id) bool {
    var current = self.find(account);
    while (current) |found| {
        if (found.inactive) return true;
        current = self.parentOf(found);
    }
    return false;
}

pub fn hasChildren(self: *const Chart, parent: Id) bool {
    for (self.accounts.values()) |account| {
        if (childOf(account, parent)) return true;
    }
    return false;
}

/// The daughters, by normalized name and then sequence.
pub fn children(self: *const Chart, scratch: Allocator, parent: Id) Allocator.Error![]const Id {
    var found: std.ArrayList(Named) = .empty;

    const texts = @import("commons/text.zig");
    for (self.accounts.values()) |account| {
        if (!childOf(account, parent)) continue;
        try found.append(scratch, .{ .key = try texts.normalize(scratch, account.name), .sequence = account.sequence, .id = account.id });
    }
    std.mem.sort(Named, found.items, {}, before);
    const result = try scratch.alloc(Id, found.items.len);
    for (result, found.items) |*id, named| id.* = named.id;
    return result;
}

/// Each account of `roots` followed by its descendants, in depth. Without recursion: a chain of accounts may be
/// deeper than the stack of a fiber takes.
pub fn ordered(self: *const Chart, scratch: Allocator, roots: []const Id) Allocator.Error![]const Id {
    var result: std.ArrayList(Id) = .empty;
    var pending: std.ArrayList(Id) = .empty;
    try stack(scratch, &pending, roots);
    while (pending.pop()) |id| {
        try result.append(scratch, id);
        try stack(scratch, &pending, try self.children(scratch, id));
    }
    return result.items;
}

pub fn subtree(self: *const Chart, scratch: Allocator, root: Id) Allocator.Error![]const Id {
    return self.ordered(scratch, &.{root});
}

/// The ids of the roots, in their order.
pub fn rootIds(self: *const Chart, scratch: Allocator) Allocator.Error![]const Id {
    var result: std.ArrayList(Id) = .empty;
    for (self.accounts.values()) |account| {
        if (account.parent == null) try result.append(scratch, account.id);
    }
    return result.items;
}

/// The accounts under the roots of expense, in the order of the chart.
pub fn expenses(self: *const Chart, scratch: Allocator) Allocator.Error![]const Id {
    var result: std.ArrayList(Id) = .empty;
    for (try self.rootIds(scratch)) |root| {
        const flags = kind.flags(self.get(root).type);
        if (flags.evolution and !flags.revenue) try result.appendSlice(scratch, (try self.subtree(scratch, root))[1..]);
    }
    return result.items;
}

/// Puts `found` on `pending` so that the first is taken first.
fn stack(scratch: Allocator, pending: *std.ArrayList(Id), found: []const Id) Allocator.Error!void {
    var left = found.len;
    while (left > 0) : (left -= 1) try pending.append(scratch, found[left - 1]);
}

/// An account with what `children` sorts it by; `key` is its normalized name.
const Named = struct { key: []const u8, sequence: u32, id: Id };

fn before(_: void, a: Named, b: Named) bool {
    const order = std.mem.order(u8, a.key, b.key);
    if (order == .eq) return a.sequence < b.sequence;
    return order == .lt;
}

fn childOf(account: Account, parent: Id) bool {
    const of = account.parent orelse return false;
    return ids.eql(of, parent);
}
