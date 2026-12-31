//! What is expected and used of a project, by item and by group of expense.
//!
//! The interface of `projects/report/`, read as `projects.report`.
const totals_of = @import("domain/projects/report/totals.zig");
pub const entries = totals_of.entries;
pub const report = totals_of.report;
pub const spending = totals_of.spending;
const types = @import("domain/projects/report/types.zig");
pub const Entry = types.Entry;
pub const Group = types.Group;
pub const Line = types.Line;
pub const Report = types.Report;
pub const Summary = types.Summary;
