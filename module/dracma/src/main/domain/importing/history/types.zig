//! The types of `importing/history`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const suggest_of = @import("domain/importing/history/suggest.zig");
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
pub const Counted = struct { text: []const u8, uses: u32 };

/// The transactions of the ledger by the key of their names and descriptions, the latest first. Made once for all the
/// lines of a document: ordering the ledger at each line took longer than all the rest of the review.
pub const Index = struct {
    ledger: *const Ledger,
    latest: []const Transaction,
    /// Where each key is in `latest`.
    keyed: std.array_hash_map.String(std.ArrayList(u32)) = .empty,

    pub const init = suggest_of.init;
    pub const add = suggest_of.addIndex;
    pub const suggest = suggest_of.suggest;
};

/// The counts of the transactions of one key, while `Index.suggest` goes through them.
pub const Found = struct {
    a: Allocator,
    categories: std.array_hash_map.Auto(Id, u32) = .empty,
    names: std.ArrayList(Name) = .empty,
    descriptions: std.ArrayList(Counted) = .empty,

    pub const add = suggest_of.addFound;
    pub const addName = suggest_of.addName;
    pub const addDescription = suggest_of.addDescription;
    pub const mostUsed = suggest_of.mostUsed;
};
