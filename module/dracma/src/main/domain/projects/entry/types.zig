//! The types of `projects/entry`.
const creation = @import("domain/ledger.zig").transaction.creation;
const edition = @import("domain/ledger.zig").transaction.update;
const links = @import("domain/projects/link.zig");
const refusals = @import("domain/shared.zig").refusal;

pub const Outcome = refusals.Outcome(links.Linked);

/// A new transaction or the edit of a stored one.
pub const Change = union(enum) { create: creation.CreateSpec, update: edition.UpdateSpec };

/// The transaction to write and where its rows go: a row left out is without project.
pub const Spec = struct { change: Change, rows: []const links.Row = &.{} };
