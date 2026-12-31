//! The types of `ledger/period`.
const std = @import("std");

const Id = @import("domain/shared.zig").id.Id;
const Money = @import("domain/shared.zig").money.Money;

/// What the realized legs add up to and, apart from it, what the ones only planned do.
pub const Balances = struct { realized: Money = .zero, planned: Money = .zero };

/// The accounts of a scope: each one of the chart that is one of the scope or under one, found once, so that asking for
/// an account costs a lookup and not a walk up the tree.
pub const Members = std.AutoHashMapUnmanaged(Id, void);
