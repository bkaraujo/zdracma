//! The types of `projects/report`. Their methods are in `totals.zig`.
const date = @import("commons/time.zig").date;
const model = @import("domain/ledger.zig").transaction;
const Transaction = model.Transaction;
const stores = @import("domain/ledger.zig").projects;
const Item = stores.Item;
const totals_of = @import("domain/projects/report/totals.zig");
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;
const Money = money.Money;

/// `entries` counts the transactions on the item; `used` only the realized legs in expense.
pub const Line = struct {
    item: Item,
    entries: u32,
    used: Money,

    pub const balance = totals_of.balanceLine;
};

/// What the project expects and spent in an account of expense right below the root, those under it included.
pub const Group = struct {
    account: Id,
    expected: Money,
    spent: Money,

    pub const balance = totals_of.balanceGroup;
};

/// What a project expects and what it spent, all its time.
pub const Summary = struct {
    expected: Money,
    spent: Money,

    pub const balance = totals_of.balanceSummary;
};

/// A project by item and by group of expense, all its time.
pub const Report = struct {
    /// In the order of creation.
    lines: []const Line,
    /// The groups with something expected or spent, in the order of the chart.
    groups: []const Group,
    expected: Money,
    /// How many have a leg on an item of the project.
    transactions: u32,

    pub const summary = totals_of.summary;
    pub const used = totals_of.used;
};

/// What an account moved: incoming less outgoing of the realized legs of the project on it.
pub const Net = struct { account: Id, value: Money };

/// What one pass over the transactions looks at: the project, the month (none: all time) and the lines to fill.
pub const Walk = struct { project: Id, month: ?date.YearMonth, lines: []Line };

/// A transaction on an item, and what its legs there spend, realized or not.
pub const Entry = struct { transaction: Transaction, value: Money };
