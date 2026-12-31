//! The types of `reporting/evolution`.
const date = @import("commons/time.zig").date;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;
const Money = money.Money;

/// `span` months from `first`; `planned` counts the legs only planned too, and `today` tells which months elapsed.
pub const Spec = struct { first: date.YearMonth, span: u16, planned: bool = false, today: date.Date };

/// The value of an account includes its subaccounts; the average is of the months elapsed.
pub const Row = struct { account: Id, values: []Money, total: Money = .zero, average: Money = .zero };

/// The report; the values of each row are in the same positions as `months`.
pub const Evolution = struct {
    months: []const date.YearMonth,
    /// The roots of income and expense, each followed by its descendants.
    rows: []const Row,
    /// Months up to that of today.
    elapsed: u16,
    /// Of the root of income by month: what the percentages are of.
    revenue: []const Money,
};
