//! Applying the events of projects. Deleting wins; what hangs from something gone is left out.
const std = @import("std");
const Allocator = std.mem.Allocator;

const stores = @import("domain/ledger.zig").projects;
const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");
const Replica = replicas.Replica;
const ids = @import("domain/shared.zig").id;

/// An event of a project, group or item.
pub fn apply(replica: *Replica, scratch: Allocator, payload: events.Payload) Allocator.Error!void {
    switch (payload) {
        .project_saved => |project| try saved(replica, project),
        .project_deleted => |spec| try deleted(replica, scratch, spec.id),
        .group_saved => |group| try groupSaved(replica, group),
        .group_deleted => |spec| try groupDeleted(replica, spec.id),
        .item_saved => |item| try itemSaved(replica, item),
        .item_deleted => |spec| try itemDeleted(replica, scratch, spec.id),
        .project_archived => |archiving| try archived(replica, archiving),
        else => {},
    }
}

fn saved(replica: *Replica, project: stores.Project) Allocator.Error!void {
    if (replica.deleted.contains(project.id)) return;
    var result = project;
    if (result.group) |group| {
        if (!replica.ledger.projects.groups.contains(group)) result.group = null;
    }
    try replica.ledger.projects.putProject(result);
}

fn deleted(replica: *Replica, scratch: Allocator, id: ids.Id) Allocator.Error!void {
    try replica.remember(&replica.deleted, id);

    const items = @import("domain/projects.zig").item;
    try items.removeProject(&replica.ledger, scratch, id);
    try replica.ledger.projects.archive(.{ .project = id, .on = null });
}

fn archived(replica: *Replica, archiving: stores.Archiving) Allocator.Error!void {
    if (replica.ledger.projects.projects.contains(archiving.project)) try replica.ledger.projects.archive(archiving);
}

fn groupSaved(replica: *Replica, group: stores.Group) Allocator.Error!void {
    if (!replica.deleted.contains(group.id)) try replica.ledger.projects.putGroup(group);
}

fn groupDeleted(replica: *Replica, id: ids.Id) Allocator.Error!void {
    try replica.remember(&replica.deleted, id);
    replica.ledger.projects.removeGroup(id);
}

fn itemSaved(replica: *Replica, item: stores.Item) Allocator.Error!void {
    var result = item;
    result.account = replica.redirected(item.account);
    const known = replica.ledger.chart.find(result.account) != null and replica.ledger.projects.projects.contains(item.project);
    if (known and !replica.deleted.contains(item.id)) try replica.ledger.projects.putItem(result);
}

fn itemDeleted(replica: *Replica, scratch: Allocator, id: ids.Id) Allocator.Error!void {
    try replica.remember(&replica.deleted, id);

    const kept = @import("domain/ledger.zig").projects;
    try kept.remove(&replica.ledger, scratch, &.{id});
}
