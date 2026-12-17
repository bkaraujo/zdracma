//! The chart of accounts of a ledger: a tree under five roots.
const std = @import("std");
const Allocator = std.mem.Allocator;

const kind = @import("domain/ledger/kind.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;

pub const Account = struct {
    id: Id,
    sequence: u32 = 0,
    parent: ?Id,
    name: []const u8,
    type: kind.Type,
    inactive: bool = false,
    /// Days of closing and of payment of a card.
    closing_day: ?u8 = null,
    due_day: ?u8 = null,
};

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

    /// Writes an account, new or not; the sequence of a new one is the next.
    pub fn put(self: *Chart, account: Account) Allocator.Error!void {
        var written = account;
        written.name = try self.arena.allocator().dupe(u8, account.name);
        written.sequence = if (self.find(account.id)) |stored| stored.sequence else self.given(account.sequence);
        try self.accounts.put(self.arena.allocator(), account.id, written);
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

    /// Each account of `roots` followed by its descendants, in depth.
    pub fn ordered(self: *const Chart, scratch: Allocator, roots: []const Id) Allocator.Error![]const Id {
        var result: std.ArrayList(Id) = .empty;
        for (roots) |root| try self.descend(scratch, &result, root);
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

    fn descend(self: *const Chart, scratch: Allocator, into: *std.ArrayList(Id), id: Id) Allocator.Error!void {
        try into.append(scratch, id);
        for (try self.children(scratch, id)) |child| try self.descend(scratch, into, child);
    }

    /// A sequence already given stays, as when restoring.
    fn given(self: *const Chart, sequence: u32) u32 {
        return if (sequence != 0) sequence else self.nextSequence();
    }

    fn nextSequence(self: *const Chart) u32 {
        var greatest: u32 = 0;
        for (self.accounts.values()) |account| greatest = @max(greatest, account.sequence);
        return greatest + 1;
    }
};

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
