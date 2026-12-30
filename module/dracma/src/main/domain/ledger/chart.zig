//! The chart of accounts of a ledger: a tree under five roots.
const std = @import("std");
const Allocator = std.mem.Allocator;

const kind = @import("domain/ledger/kind.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const Limit = @import("domain/shared/limit.zig").Limit;

/// An account of the chart; only the roots have no parent.
pub const Account = struct {
    id: Id,
    /// Given once by `Chart.put`, which numbers a new one that comes with 0.
    sequence: u32 = 0,
    parent: ?Id,
    name: []const u8,
    type: kind.Type,
    inactive: bool = false,
    /// Days of closing and of payment of a card.
    closing_day: ?u8 = null,
    due_day: ?u8 = null,
};

/// The most levels an account may be under its root: what `chart_edit` lets be made. What was written before the limit
/// is read as it is.
pub const account_depth = Limit.of(.{ .id = "account.depth", .max = 2 });
pub const depth_max = account_depth.max;

/// The accounts of a ledger, a tree by their `parent`.
pub const Chart = struct {
    /// Owns the names; a replaced one stays until `deinit`.
    arena: std.heap.ArenaAllocator,
    /// In the order of writing.
    accounts: std.array_hash_map.Auto(Id, Account) = .empty,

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
        if (self.loops(account)) written.parent = self.rootFor(account.type);
        written.sequence = if (self.find(account.id)) |stored| stored.sequence else self.given(account.sequence);
        try self.accounts.put(self.arena.allocator(), account.id, written);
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

    pub fn remove(self: *Chart, id: Id) void {
        _ = self.accounts.orderedRemove(id);
    }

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
        return self.depth(account) == depth_max;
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
        std.mem.sort(Named, found.items, {}, Named.before);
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

    /// A sequence already given stays, as when restoring.
    fn given(self: *const Chart, sequence: u32) u32 {
        return if (sequence != 0) sequence else self.nextSequence();
    }

    fn nextSequence(self: *const Chart) u32 {
        var greatest: u32 = 0;
        for (self.accounts.values()) |account| greatest = @max(greatest, account.sequence);
        if (greatest < std.math.maxInt(u32)) return greatest + 1;
        // The last number is taken, as a client could once make it: the first one free.
        var free: u32 = 1;
        while (self.taken(free)) free += 1;
        return free;
    }

    fn taken(self: *const Chart, sequence: u32) bool {
        for (self.accounts.values()) |account| {
            if (account.sequence == sequence) return true;
        }
        return false;
    }
};

/// Puts `found` on `pending` so that the first is taken first.
fn stack(scratch: Allocator, pending: *std.ArrayList(Id), found: []const Id) Allocator.Error!void {
    var left = found.len;
    while (left > 0) : (left -= 1) try pending.append(scratch, found[left - 1]);
}

/// An account with what `Chart.children` sorts it by; `key` is its normalized name.
const Named = struct {
    key: []const u8,
    sequence: u32,
    id: Id,

    fn before(_: void, a: Named, b: Named) bool {
        const order = std.mem.order(u8, a.key, b.key);
        if (order == .eq) return a.sequence < b.sequence;
        return order == .lt;
    }
};

fn childOf(account: Account, parent: Id) bool {
    const of = account.parent orelse return false;
    return ids.eql(of, parent);
}
