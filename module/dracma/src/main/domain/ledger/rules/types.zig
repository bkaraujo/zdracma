//! The types of `ledger/rules`. Their methods are in `writing.zig`.
const std = @import("std");

const writing_of = @import("domain/ledger/rules/writing.zig");
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// Of `category`, `description` and `note` at least one is there; `uses` counts the lines imported it was applied to.
pub const Rule = struct {
    id: Id,
    prefix: []const u8,
    category: ?Id = null,
    description: ?[]const u8 = null,
    note: ?[]const u8 = null,
    uses: u32 = 0,

    pub const empty = writing_of.empty;
};

/// The rules of a ledger, by id.
pub const Rules = struct {
    /// Owns the texts; what is replaced lives until `deinit`.
    arena: std.heap.ArenaAllocator,
    map: std.array_hash_map.Auto(Id, Rule) = .empty,

    pub const init = writing_of.init;
    pub const deinit = writing_of.deinit;
    pub const put = writing_of.put;
    pub const remove = writing_of.remove;
    pub const removeCategories = writing_of.removeCategories;
    pub const of = writing_of.of;
    pub const list = writing_of.list;
};
