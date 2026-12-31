//! The methods of the store of projects.
const std = @import("std");
const Allocator = std.mem.Allocator;

const model = @import("domain/ledger.zig").transaction;
const types = @import("domain/projects/store/types.zig");
const Archiving = types.Archiving;
const Group = types.Group;
const Item = types.Item;
const Project = types.Project;
const Projects = types.Projects;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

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
