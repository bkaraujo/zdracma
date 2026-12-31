//! Projects, groups of projects and the items of the projects of one ledger.
const std = @import("std");
const Allocator = std.mem.Allocator;

const model = @import("domain/ledger/transaction.zig");
const date = @import("domain/shared.zig").date;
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

    pub fn init(gpa: Allocator) Projects {
        return .{ .arena = .init(gpa) };
    }

    pub fn deinit(self: *Projects) void {
        self.arena.deinit();
    }

    pub fn putProject(self: *Projects, project: Project) Allocator.Error!void {
        const arena = self.arena.allocator();
        var copy = project;
        copy.name = try arena.dupe(u8, project.name);
        try self.projects.put(arena, copy.id, copy);
    }

    pub fn putGroup(self: *Projects, group: Group) Allocator.Error!void {
        const arena = self.arena.allocator();
        var copy = group;
        copy.name = try arena.dupe(u8, group.name);
        try self.groups.put(arena, copy.id, copy);
    }

    /// Keeps the order of creation: of the stored one, of the item sent, or the next.
    pub fn putItem(self: *Projects, item: Item) Allocator.Error!void {
        const arena = self.arena.allocator();
        var copy = item;
        copy.description = try arena.dupe(u8, item.description);
        if (self.items.get(item.id)) |stored| copy.written = stored.written;
        if (copy.written == 0) copy.written = self.writes + 1;
        try self.items.put(arena, copy.id, copy);
        self.writes = @max(self.writes, copy.written);
    }

    pub fn archive(self: *Projects, archiving: Archiving) Allocator.Error!void {
        if (archiving.on) |day| return self.archived.put(self.arena.allocator(), archiving.project, day);
        _ = self.archived.orderedRemove(archiving.project);
    }

    pub fn isArchived(self: *const Projects, project: Id) bool {
        return self.archived.contains(project);
    }

    /// True when the item is of an archived project.
    pub fn itemArchived(self: *const Projects, item: Id) bool {
        const found = self.items.get(item) orelse return false;
        return self.isArchived(found.project);
    }

    /// True when a leg of `transaction` is on an item of an archived project.
    pub fn touchesArchived(self: *const Projects, transaction: model.Transaction) bool {
        for (transaction.legs) |leg| {
            if (self.itemArchived(leg.item orelse continue)) return true;
        }
        return false;
    }

    /// The projects of the group are left without one.
    pub fn removeGroup(self: *Projects, id: Id) void {
        _ = self.groups.orderedRemove(id);
        for (self.projects.values()) |*project| {
            if (std.meta.eql(project.group, @as(?Id, id))) project.group = null;
        }
    }
};
