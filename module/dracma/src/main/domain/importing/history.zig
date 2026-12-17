//! How the lines of a name were written before, in all transactions of the ledger.
const std = @import("std");
const Allocator = std.mem.Allocator;

const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const model = @import("domain/ledger/transaction.zig");
const Transaction = model.Transaction;
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const keys = @import("domain/importing/name_key.zig");

/// A name shown in a category, and how many times.
pub const Name = struct { text: []const u8, category: Id, uses: u32 };

pub const Suggestion = struct {
    /// The most used one; the first seen on a tie.
    category: ?Id = null,
    /// The most used first, then the latest.
    names: []const Name = &.{},
    /// The most used first.
    descriptions: []const []const u8 = &.{},
};

const Counted = struct { text: []const u8, uses: u32 };

/// The category of a transaction: the first account out of `imported` that isn't of money, or the first out of it.
fn categoryOf(ledger: *const Ledger, transaction: Transaction, imported: Id) ?Id {
    var first: ?Id = null;

    const kind = @import("domain/ledger/kind.zig");
    for (transaction.legs) |leg| {
        if (ids.eql(leg.account, imported)) continue;
        if (kind.flags(ledger.chart.get(leg.account).type).nature != .finance) return leg.account;
        first = first orelse leg.account;
    }
    return first;
}

const Found = struct {
    a: Allocator,
    categories: std.array_hash_map.Auto(Id, u32) = .empty,
    names: std.ArrayList(Name) = .empty,
    descriptions: std.ArrayList(Counted) = .empty,

    fn add(self: *Found, transaction: Transaction, category: Id) Allocator.Error!void {
        const slot = try self.categories.getOrPutValue(self.a, category, 0);
        slot.value_ptr.* += 1;
        try self.addName(transaction.name orelse transaction.shown(), category);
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

/// What the history says of the lines named `name`, imported into `account`.
pub fn suggest(ledger: *const Ledger, a: Allocator, account: Id, name: []const u8) Allocator.Error!Suggestion {
    const key = try keys.nameKey(a, name);
    if (key.len == 0) return .{};
    var found: Found = .{ .a = a };
    // Latest first, so that stable sorts keep the latest before on a tie.
    for (try latest(ledger, a)) |transaction| {
        if (!try named(a, transaction, key)) continue;
        const category = categoryOf(ledger, transaction, account) orelse continue;
        try found.add(transaction, category);
    }
    std.mem.sort(Name, found.names.items, {}, moreUsed);
    std.mem.sort(Counted, found.descriptions.items, {}, countedMore);
    const descriptions = try a.alloc([]const u8, found.descriptions.items.len);
    for (descriptions, found.descriptions.items) |*text, counted| text.* = counted.text;
    return .{ .category = found.mostUsed(), .names = found.names.items, .descriptions = descriptions };
}

fn latest(ledger: *const Ledger, a: Allocator) Allocator.Error![]const Transaction {
    const result = try a.dupe(Transaction, ledger.transactions.all());

    const queries = @import("domain/ledger/queries.zig");
    std.mem.sort(Transaction, result, {}, queries.newer);
    return result;
}

/// Whether the name or the description of the transaction has the key.
fn named(a: Allocator, transaction: Transaction, key: []const u8) Allocator.Error!bool {
    for ([_]?[]const u8{ transaction.name, transaction.description }) |text| {
        if (std.mem.eql(u8, try keys.nameKey(a, text orelse continue), key)) return true;
    }
    return false;
}

fn moreUsed(_: void, a: Name, b: Name) bool {
    return a.uses > b.uses;
}

fn countedMore(_: void, a: Counted, b: Counted) bool {
    return a.uses > b.uses;
}
