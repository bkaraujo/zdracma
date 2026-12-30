//! Projects and their groups. These only decide: the answer is written with the store.
const std = @import("std");
const Allocator = std.mem.Allocator;

const texts = @import("commons/text.zig");
const stores = @import("domain/projects/store.zig");
const Archiving = stores.Archiving;
const Group = stores.Group;
const Project = stores.Project;
const Projects = stores.Projects;
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const Limit = @import("domain/shared/limit.zig").Limit;
const refusals = @import("domain/shared/refusal.zig");
const Outcome = refusals.Outcome;
const Refusal = refusals.Refusal;

/// The name of a project or of a group, in characters.
pub const project_name = Limit.of(.{ .id = "project.name", .max = 60 });
pub const name_max = project_name.max;

/// The keys of the messages a refused name gives: projects and groups have the same rules and texts of their own.
const Keys = struct { required: []const u8, too_long: []const u8, repeated: []const u8 };

/// The messages of the name of a project.
const project_keys: Keys = .{ .required = "project.name.required", .too_long = "project.name.too_long", .repeated = "project.name.repeated" };

/// The messages of the name of a group.
const group_keys: Keys = .{
    .required = "project.group.name.required",
    .too_long = "project.group.name.too_long",
    .repeated = "project.group.name.repeated",
};

/// A new project, or the new name of the one of `id`.
pub fn save(projects: *const Projects, a: Allocator, id: Id, name: []const u8) Allocator.Error!Outcome(Project) {
    const stripped = try texts.compose(a, texts.strip(name));
    if (try nameRefusal(a, projects.projects.values(), .{ .id = id, .name = stripped }, project_keys)) |refused| {
        return .{ .refused = refused };
    }
    if (projects.isArchived(id)) return .{ .refused = archived(id) };
    const group = if (projects.projects.get(id)) |stored| stored.group else null;
    return .{ .done = .{ .id = id, .name = stripped, .group = group } };
}

/// The new name of a project that exists.
pub fn rename(projects: *const Projects, a: Allocator, id: Id, name: []const u8) Allocator.Error!Outcome(Project) {
    if (!projects.projects.contains(id)) return .{ .refused = missing(id) };
    return save(projects, a, id, name);
}

pub fn saveGroup(projects: *const Projects, a: Allocator, id: Id, name: []const u8) Allocator.Error!Outcome(Group) {
    const stripped = try texts.compose(a, texts.strip(name));
    if (try nameRefusal(a, projects.groups.values(), .{ .id = id, .name = stripped }, group_keys)) |refused| {
        return .{ .refused = refused };
    }
    return .{ .done = .{ .id = id, .name = stripped } };
}

pub fn renameGroup(projects: *const Projects, a: Allocator, id: Id, name: []const u8) Allocator.Error!Outcome(Group) {
    if (!projects.groups.contains(id)) return .{ .refused = missingGroup(id) };
    return saveGroup(projects, a, id, name);
}

/// The project in `group`, or in none.
pub fn assign(projects: *const Projects, id: Id, group: ?Id) Outcome(Project) {
    var project = projects.projects.get(id) orelse return .{ .refused = missing(id) };
    if (projects.isArchived(id)) return .{ .refused = archived(id) };
    if (group) |wanted| {
        if (!projects.groups.contains(wanted)) return .{ .refused = missingGroup(wanted) };
    }
    project.group = group;
    return .{ .done = project };
}

pub fn delete(projects: *const Projects, id: Id) Outcome(Id) {
    if (!projects.projects.contains(id)) return .{ .refused = missing(id) };
    return if (projects.isArchived(id)) .{ .refused = archived(id) } else .{ .done = id };
}

/// The project archived on `on`: read only, out of the main list.
pub fn archive(projects: *const Projects, id: Id, on: date.Date) Outcome(Archiving) {
    if (!projects.projects.contains(id)) return .{ .refused = missing(id) };
    if (projects.isArchived(id)) return .{ .refused = archived(id) };
    return .{ .done = .{ .project = id, .on = on } };
}

/// An archived project open again.
pub fn reopen(projects: *const Projects, id: Id) Outcome(Archiving) {
    if (!projects.projects.contains(id)) return .{ .refused = missing(id) };
    if (!projects.isArchived(id)) return .{ .refused = Refusal.rule("project.not_archived") };
    return .{ .done = .{ .project = id, .on = null } };
}

/// Nothing of an archived project changes: its name, group, items or the legs on them.
pub fn archived(id: Id) Refusal {
    return Refusal.rule("project.archived").with("id", .{ .id = id });
}

pub fn deleteGroup(projects: *const Projects, id: Id) Outcome(Id) {
    return if (projects.groups.contains(id)) .{ .done = id } else .{ .refused = missingGroup(id) };
}

pub fn missing(id: Id) Refusal {
    return Refusal.notFound("project.not_found").with("id", .{ .id = id });
}

pub fn missingGroup(id: Id) Refusal {
    return Refusal.notFound("project.group.not_found").with("id", .{ .id = id });
}

/// A name asked for and whose it is: the one of the same id is not another with the name.
const Named = struct { id: Id, name: []const u8 };

/// Required, short enough, and of no other one, ignoring case but not accents.
fn nameRefusal(a: Allocator, others: anytype, named: Named, keys: Keys) Allocator.Error!?Refusal {
    if (named.name.len == 0) return Refusal.validation(keys.required);
    if (project_name.over(texts.length(named.name))) return Refusal.validation(keys.too_long).with("max", .{ .plain = name_max });
    const capitals = try texts.upper(a, named.name);
    for (others) |other| {
        if (ids.eql(other.id, named.id)) continue;
        if (std.mem.eql(u8, try texts.upper(a, other.name), capitals)) {
            return Refusal.rule(keys.repeated).with("name", .{ .text = named.name });
        }
    }
    return null;
}

/// By name, then by id.
pub fn sorted(a: Allocator, comptime T: type, values: []const T) Allocator.Error![]const T {
    // Each value with its normalized name, worked out once and not at each comparison.
    const keyed = try a.alloc(struct { key: []const u8, value: T }, values.len);
    for (keyed, values) |*entry, value| entry.* = .{ .key = try texts.normalize(a, value.name), .value = value };
    const Entry = @TypeOf(keyed[0]);
    std.mem.sort(Entry, keyed, {}, struct {
        fn before(_: void, x: Entry, y: Entry) bool {
            const order = std.mem.order(u8, x.key, y.key);
            return if (order == .eq) std.mem.lessThan(u8, &x.value.id, &y.value.id) else order == .lt;
        }
    }.before);
    const result = try a.alloc(T, values.len);
    for (result, keyed) |*value, entry| value.* = entry.value;
    return result;
}
