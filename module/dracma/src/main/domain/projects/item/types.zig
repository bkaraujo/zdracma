//! The types of `projects/item`.
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;

/// An item as it is asked for: `account` is one of expense, and `expected` what is to be spent on it.
pub const Spec = struct { id: Id, project: Id, account: Id, description: []const u8, expected: money.Money };

/// Whose items `of` looks for.
pub const Owner = union(enum) { project: Id, accounts: []const Id };
