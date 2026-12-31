//! How the lines of a name were written before, in all transactions of the ledger.
const std = @import("std");
const Allocator = std.mem.Allocator;

const keys = @import("domain/importing/name_key.zig");
const ledgers = @import("domain/ledger.zig");
const Ledger = ledgers.Ledger;
const model = @import("domain/ledger.zig").transaction;
const Transaction = model.Transaction;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// A name shown in a category, and how many times.
pub const Name = struct { text: []const u8, category: Id, uses: u32 };

/// What the history proposes for the lines of a name; empty when it was never written.
pub const Suggestion = struct {
    /// The most used one; the first seen on a tie.
    category: ?Id = null,
    /// The most used first, then the latest.
    names: []const Name = &.{},
    /// The most used first.
    descriptions: []const []const u8 = &.{},
};

/// A description and how many times it was used.
const Counted = struct { text: []const u8, uses: u32 };

/// The category of a transaction: the first account out of `imported` that isn't of money, or the first out of it.
fn categoryOf(ledger: *const Ledger, transaction: Transaction, imported: Id) ?Id {
    var first: ?Id = null;

    const kind = @import("domain/ledger.zig").kind;
    for (transaction.legs) |leg| {
        if (ids.eql(leg.account, imported)) continue;
        if (kind.flags(ledger.chart.get(leg.account).type).nature != .finance) return leg.account;
        first = first orelse leg.account;
    }
    return first;
}

/// The transactions of the ledger by the key of their names and descriptions, the latest first. Made once for all the
/// lines of a document: ordering the ledger at each line took longer than all the rest of the review.
pub const Index = struct {
    ledger: *const Ledger,
    latest: []const Transaction,
    /// Where each key is in `latest`.
    keyed: std.array_hash_map.String(std.ArrayList(u32)) = .empty,

    pub fn init(ledger: *const Ledger, a: Allocator) Allocator.Error!Index {
        const latest = try a.dupe(Transaction, ledger.transactions.all());

        const queries = @import("domain/ledger.zig").transaction.queries;
        std.mem.sort(Transaction, latest, {}, queries.newer);
        var result: Index = .{ .ledger = ledger, .latest = latest };
        for (latest, 0..) |transaction, at| {
            for ([_]?[]const u8{ transaction.name, transaction.description }) |text| {
                try result.add(a, try keys.nameKey(a, text orelse continue), @intCast(at));
            }
        }
        return result;
    }

    /// Once for a transaction, even when its name and its description have the same key.
    fn add(self: *Index, a: Allocator, key: []const u8, at: u32) Allocator.Error!void {
        const slot = try self.keyed.getOrPutValue(a, key, .empty);
        if (slot.value_ptr.getLastOrNull() == at) return;
        try slot.value_ptr.append(a, at);
    }

    /// What the history says of the lines named `name`, imported into `account`.
    pub fn suggest(self: *const Index, a: Allocator, account: Id, name: []const u8) Allocator.Error!Suggestion {
        const key = try keys.nameKey(a, name);
        if (key.len == 0) return .{};
        const places = self.keyed.get(key) orelse return .{};
        var found: Found = .{ .a = a };
        // Latest first, so that stable sorts keep the latest before on a tie.
        for (places.items) |at| {
            const category = categoryOf(self.ledger, self.latest[at], account) orelse continue;
            try found.add(self.latest[at], category, !self.ledger.chart.frozen(category));
        }
        std.mem.sort(Name, found.names.items, {}, moreUsed);
        std.mem.sort(Counted, found.descriptions.items, {}, countedMore);
        const descriptions = try a.alloc([]const u8, found.descriptions.items.len);
        for (descriptions, found.descriptions.items) |*text, counted| text.* = counted.text;
        return .{ .category = found.mostUsed(), .names = found.names.items, .descriptions = descriptions };
    }
};

/// The counts of the transactions of one key, while `Index.suggest` goes through them.
const Found = struct {
    a: Allocator,
    categories: std.array_hash_map.Auto(Id, u32) = .empty,
    names: std.ArrayList(Name) = .empty,
    descriptions: std.ArrayList(Counted) = .empty,

    /// An inactive category takes no new line: only the description of what went there is of use.
    fn add(self: *Found, transaction: Transaction, category: Id, active: bool) Allocator.Error!void {
        if (active) {
            const slot = try self.categories.getOrPutValue(self.a, category, 0);
            slot.value_ptr.* += 1;
            try self.addName(transaction.name orelse transaction.shown(), category);
        }
        if (transaction.description) |description| try self.addDescription(description);
    }

    fn addName(self: *Found, text: []const u8, category: Id) Allocator.Error!void {
        for (self.names.items) |*name| {
            if (!ids.eql(name.category, category) or !std.mem.eql(u8, name.text, text)) continue;
            name.uses += 1;
            return;
        }
        try self.names.append(self.a, .{ .text = text, .category = category, .uses = 1 });
    }

    fn addDescription(self: *Found, text: []const u8) Allocator.Error!void {
        for (self.descriptions.items) |*counted| {
            if (!std.mem.eql(u8, counted.text, text)) continue;
            counted.uses += 1;
            return;
        }
        try self.descriptions.append(self.a, .{ .text = text, .uses = 1 });
    }

    fn mostUsed(self: *const Found) ?Id {
        var result: ?Id = null;
        var greatest: u32 = 0;
        for (self.categories.keys(), self.categories.values()) |id, uses| {
            if (uses > greatest) result = id;
            greatest = @max(greatest, uses);
        }
        return result;
    }
};

fn moreUsed(_: void, a: Name, b: Name) bool {
    return a.uses > b.uses;
}

fn countedMore(_: void, a: Counted, b: Counted) bool {
    return a.uses > b.uses;
}
