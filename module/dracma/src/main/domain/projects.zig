//! The projects of a ledger: simple plans, with groups and items, and the legs of transactions linked to them. One
//! namespace per subject: `store`, `project`, `item`, `link`, `entry` and `report`.
//!
//! The public API of `projects`: the files of `projects/` are private, and the build refuses them to the rest of the
//! code (`layer`).
pub const entry = @import("domain/projects/entry.zig");
pub const item = @import("domain/projects/item.zig");
pub const link = @import("domain/projects/link.zig");
pub const project = @import("domain/projects/project.zig");
pub const report = @import("domain/projects/report.zig");
pub const store = @import("domain/projects/store.zig");
pub const Projects = store.Projects;
