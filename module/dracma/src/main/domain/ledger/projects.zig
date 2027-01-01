//! The projects of a ledger, their groups and their items. What may be done with them is of `projects`.
//!
//! The interface of `ledger/projects/`, read as `ledger.projects`.
const items_of = @import("domain/ledger/projects/items.zig");
pub const of = items_of.of;
pub const remove = items_of.remove;
pub const without = items_of.without;
const types = @import("domain/ledger/projects/types.zig");
pub const Archiving = types.Archiving;
pub const Group = types.Group;
pub const Item = types.Item;
pub const Owner = types.Owner;
pub const Project = types.Project;
pub const Projects = types.Projects;
