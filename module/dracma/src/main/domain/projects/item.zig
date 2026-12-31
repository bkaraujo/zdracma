//! The items of a project, and taking them out: the legs on them are left without project.
//!
//! The interface of `projects/item/`, read as `projects.item`.
const rules_of = @import("domain/projects/item/rules.zig");
pub const create = rules_of.create;
pub const delete = rules_of.delete;
pub const description_max = rules_of.description_max;
pub const description_min = rules_of.description_min;
pub const item_description = rules_of.item_description;
pub const missing = rules_of.missing;
pub const of = rules_of.of;
pub const remove = rules_of.remove;
pub const removeProject = rules_of.removeProject;
pub const unlink = rules_of.unlink;
pub const update = rules_of.update;
pub const without = rules_of.without;
const types = @import("domain/projects/item/types.zig");
pub const Owner = types.Owner;
pub const Spec = types.Spec;
