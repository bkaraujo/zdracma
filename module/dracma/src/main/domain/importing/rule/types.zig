//! The types of `importing/rule`.
const std = @import("std");

const rules_of = @import("domain/importing/rule/rules.zig");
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

    pub const empty = rules_of.empty;
};

/// The rules of a ledger, by id.
pub const Rules = struct {
    /// Owns the texts; what is replaced lives until `deinit`.
    arena: std.heap.ArenaAllocator,
    map: std.array_hash_map.Auto(Id, Rule) = .empty,

    pub const init = rules_of.init;
    pub const deinit = rules_of.deinit;
    pub const put = rules_of.put;
    pub const remove = rules_of.remove;
    pub const removeCategories = rules_of.removeCategories;
    pub const of = rules_of.of;
    pub const list = rules_of.list;
};

/// A rule as it is asked for, its texts as typed: `save` cleans and checks it.
pub const Spec = struct { id: Id, prefix: []const u8, category: ?Id = null, description: ?[]const u8 = null, note: ?[]const u8 = null };
