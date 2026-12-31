//! The types of `ledger/statement`: the statement, its lines and its figures. Their methods are in `single.zig`; what
//! builds a statement, in `view.zig`.
const std = @import("std");

const date = @import("commons/time.zig").date;
const periods = @import("domain/ledger/period.zig");
const single = @import("domain/ledger/statement/single.zig");
const model = @import("domain/ledger/transaction/types.zig");
const Leg = model.Leg;
const Transaction = model.Transaction;
const Money = @import("domain/shared.zig").money.Money;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// A transaction with the legs of the period only.
pub const Line = struct {
    tx: *const Transaction,
    legs: []const Leg,

    pub const realized = single.realized;
};

/// Which lines the figures count: the realized, all, or the planned.
pub const Show = enum {
    realized,
    both,
    planned,

    pub const counts = single.counts;
};

/// Saldo inicial, entradas and saídas of what a `Show` counts; the opening has the planned before the period unless it
/// counts only the realized.
pub const Figures = struct {
    opening: Money,
    increases: Money = .zero,
    decreases: Money = .zero,

    pub const closing = single.closingFigures;
};

/// Borrows from the ledger: valid until it changes.
pub const Statement = struct {
    /// The first account of the scope.
    account: Id,
    /// The accounts whose legs count, with their subaccounts.
    scope: []const Id,
    /// The accounts of the scope, with their subaccounts, found once.
    members: periods.Members,
    first: date.Date,
    last: date.Date,
    /// Realized before the period.
    opening: Money,
    /// Planned before the period.
    pending: Money,
    lines: []const Line,

    pub const value = single.value;
    pub const valueOf = single.valueOf;
    pub const holds = single.holds;
    pub const increases = single.increases;
    pub const decreases = single.decreases;
    pub const closing = single.closing;
    pub const figures = single.figures;
    pub const counterparts = single.counterparts;
    pub const touched = single.touched;
};
