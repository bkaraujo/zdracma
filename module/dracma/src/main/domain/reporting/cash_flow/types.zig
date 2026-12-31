//! The types of `reporting/cash_flow`.
const date = @import("commons/time.zig").date;
const sums = @import("domain/reporting/sums.zig");
const money = @import("domain/shared.zig").money;
const Money = money.Money;

/// The months up to `last`, `span` of them.
pub const Spec = struct { last: date.YearMonth, span: u16 };

/// What one transaction moved in the money of one month: positive came in, negative went out.
pub const Line = struct { month: date.YearMonth, value: Money };

/// The flow of each month, in the same position as in `months`, and of all of them.
pub const CashFlow = struct {
    months: []const date.YearMonth,
    flows: []const sums.Flow,
    total: sums.Flow,
};
