//! Which item each leg of a transaction is on. A row (account and memo) is linked, in all its installments; reversals
//! and refunds follow the leg they undo.
//!
//! The interface of `projects/link/`, read as `projects.link`.
const rows_of = @import("domain/projects/link/rows.zig");
pub const follow = rows_of.follow;
pub const link = rows_of.link;
const types = @import("domain/projects/link/types.zig");
pub const Link = types.Link;
pub const Linked = types.Linked;
pub const Row = types.Row;
