//! The types of `persistence/finance_rows`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const budgets = @import("domain/ledger.zig").budgets;
const projects = @import("domain/ledger.zig").projects;

/// What stops a row from being read: a cell missing or not of its type, or no memory.
pub const Error = error{BadRow} || Allocator.Error;

/// A line of a budget: its year, and the item.
pub const Planned = struct { year: u16, item: budgets.Item };

/// A project, and the day it was archived.
pub const Kept = struct { project: projects.Project, archived: ?date.Date };
