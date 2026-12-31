//! The types of `reporting/net_worth`.
const date = @import("commons/time.zig").date;
const model = @import("domain/ledger.zig").transaction;
const sums = @import("domain/reporting/sums.zig");
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;
const Money = money.Money;

/// `raised` is what made the asset or the debt grow, `amortized` what made it shrink.
pub const Month = struct { previous: Money, raised: Money, amortized: Money, balance: Money };

/// An asset or a liability month by month, its subaccounts included; what a liability owes is positive.
pub const Row = struct {
    account: Id,
    liability: bool,
    months: []const Month,
    /// From the balance of the first month to that of the last.
    variation: Money,
};

/// The report: the roots of assets and liabilities, each followed by its descendants.
pub const NetWorth = struct {
    months: []const date.YearMonth,
    rows: []const Row,
    /// Assets less liabilities before the first month, and at the end of each.
    previous: Money,
    worth: []const Money,
};

/// What came before the first month, and what moved in each.
pub const Moved = struct { before: Money = .zero, months: []sums.Flow };

/// `span` months from `first`.
pub const Period = struct { first: date.YearMonth, span: u16 };

/// A transaction of an account in a period of the report, with what its realized legs there moved.
pub const Line = struct {
    transaction: model.Transaction,
    /// As the statement of the account reads it.
    value: Money,
    /// The accounts of its legs of the period outside the account.
    counterparts: []const Id,
};

/// The account, with its subaccounts, and the days whose transactions are listed.
pub const LinesSpec = struct { account: Id, range: date.Range };
