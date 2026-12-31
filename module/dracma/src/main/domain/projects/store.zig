//! Projects, groups of projects and the items of the projects of one ledger.
//!
//! The interface of `projects/store/`, read as `projects.store`.
const types = @import("domain/projects/store/types.zig");
pub const Archiving = types.Archiving;
pub const Group = types.Group;
pub const Item = types.Item;
pub const Project = types.Project;
pub const Projects = types.Projects;
