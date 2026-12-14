//! Projects, groups of projects and the items of the projects of one ledger.
const std = @import("std");
const ids = @import("id.zig");
const money = @import("money.zig");
const Allocator = std.mem.Allocator;
const Id = ids.Id;

/// A project is in one group at most.
pub const Project = struct { id: Id, name: []const u8, group: ?Id = null };
pub const Group = struct { id: Id, name: []const u8 };
pub const Item = struct { id: Id, project: Id, account: Id, description: []const u8, expected: money.Money, written: u64 = 0 };

pub const Projects = struct {
    /// Owns the texts; what is replaced lives until `deinit`.
    arena: std.heap.ArenaAllocator,
    projects: std.array_hash_map.Auto(Id, Project) = .empty,
    groups: std.array_hash_map.Auto(Id, Group) = .empty,
    items: std.array_hash_map.Auto(Id, Item) = .empty,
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

    /// The projects of the group are left without one.
    pub fn removeGroup(self: *Projects, id: Id) void {
        _ = self.groups.orderedRemove(id);
        for (self.projects.values()) |*project| {
            if (std.meta.eql(project.group, @as(?Id, id))) project.group = null;
        }
    }
};
