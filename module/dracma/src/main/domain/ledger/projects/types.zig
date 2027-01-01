//! The types of `ledger/projects`. Their methods are in `writing.zig`.
const std = @import("std");

const date = @import("commons/time.zig").date;
const writing_of = @import("domain/ledger/projects/writing.zig");
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;

/// A project is in one group at most.
pub const Project = struct { id: Id, name: []const u8, group: ?Id = null };

/// A name that brings projects together.
pub const Group = struct { id: Id, name: []const u8 };

/// The day a project was archived, or null when it is reopened.
pub const Archiving = struct { project: Id, on: ?date.Date };

/// What a project expects to spend on something, in an account of expense. `written` is its order of creation, which
/// `Projects.putItem` gives to one that comes with 0.
pub const Item = struct { id: Id, project: Id, account: Id, description: []const u8, expected: money.Money, written: u64 = 0 };

/// The projects of a ledger, their groups and their items, each by id.
pub const Projects = struct {
    /// Owns the texts; what is replaced lives until `deinit`.
    arena: std.heap.ArenaAllocator,
    projects: std.array_hash_map.Auto(Id, Project) = .empty,
    groups: std.array_hash_map.Auto(Id, Group) = .empty,
    items: std.array_hash_map.Auto(Id, Item) = .empty,
    /// The day each archived project was archived: it is read only.
    archived: std.array_hash_map.Auto(Id, date.Date) = .empty,
    writes: u64 = 0,

    pub const init = writing_of.init;
    pub const deinit = writing_of.deinit;
    pub const putProject = writing_of.putProject;
    pub const putGroup = writing_of.putGroup;
    pub const putItem = writing_of.putItem;
    pub const archive = writing_of.archive;
    pub const isArchived = writing_of.isArchived;
    pub const itemArchived = writing_of.itemArchived;
    pub const touchesArchived = writing_of.touchesArchived;
    pub const removeGroup = writing_of.removeGroup;
};

/// Whose items `of` looks for.
pub const Owner = union(enum) { project: Id, accounts: []const Id };
