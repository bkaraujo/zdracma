//! Projects and their groups. These only decide: the answer is written with the store.
//!
//! The interface of `projects/project/`, read as `projects.project`.
const rules_of = @import("domain/projects/project/rules.zig");
pub const archive = rules_of.archive;
pub const archived = rules_of.archived;
pub const assign = rules_of.assign;
pub const delete = rules_of.delete;
pub const deleteGroup = rules_of.deleteGroup;
pub const missing = rules_of.missing;
pub const missingGroup = rules_of.missingGroup;
pub const name_max = rules_of.name_max;
pub const project_name = rules_of.project_name;
pub const rename = rules_of.rename;
pub const renameGroup = rules_of.renameGroup;
pub const reopen = rules_of.reopen;
pub const save = rules_of.save;
pub const saveGroup = rules_of.saveGroup;
pub const sorted = rules_of.sorted;
