//! The types of `reporting/overview`. The functions are in the other files of the directory; a type names the ones that
//! are its methods.
const overview_use_case = @import("application/reporting/overview/overview_use_case.zig");
const date = @import("commons/time.zig").date;
const ledgers = @import("domain/ledger.zig");
const Ledger = ledgers.Ledger;
const Money = @import("domain/shared.zig").money.Money;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// What came into the accounts of money in a month, and what went out of them.
pub const Moved = struct { month: date.YearMonth, incoming: Money, outgoing: Money };

/// Início: the months, the oldest first, and what came in and went out in all of them.
pub const Home = struct { months: []const Moved, incoming: Money, outgoing: Money, net: Money };

/// An expense month well above its average (25% more), or well below it (15% less).
pub const Heat = enum { none, high, low };

/// A value of Evolução; `share` is of the month's income, in hundredths of a percent, for an expense month with income.
pub const Cell = struct { value: Money, share: ?i64 = null, heat: Heat = .none };

/// Receitas, an account right under Despesas, or the result.
pub const Kind = enum { income, expense, result };

/// A line of the table of Evolução.
pub const Row = struct {
    /// None for the result.
    id: ?Id,
    name: []const u8,
    kind: Kind,
    /// Of a group right under Despesas, as Plano de contas numbers them; 0 for the others.
    color: u32,
    /// The twelve months, then the total and the average.
    cells: [14]Cell,
    /// Steps from the root; told with `Spec.all`.
    depth: u8 = 0,
};

/// Evolução of a year; the result is always the last row.
pub const Evolution = struct { year: u16, rows: []const Row };

/// Evolução of `year`, the months gone by as of `today`; with `planned`, the planned count too. With `all`, every account
/// of income and expense in the tree's order, as the desktop lists them; without it, Receitas and the accounts right
/// under Despesas, as the web does.
pub const Spec = struct { year: u16, today: date.Date, planned: bool = false, search: []const u8 = "", all: bool = false };

/// What a row needs to be listed: the search, the months of the average and the income of each month.
pub const Shown = struct { wanted: []const u8, window: Window, revenue: []const Money, all: bool };

/// Months of a year, both ends in.
pub const Span = struct { year: u16, first: u8, last: u8 };

/// A value of Evolução: its row (none for the result) and its column (0 to 11 a month, 12 the total, 13 the average).
/// With `all`, of any account, and the average lists only the months it is of.
pub const Asked = struct { year: u16, account: ?Id, column: u8, planned: bool, all: bool = false };

/// A transaction of a value: which one it is, the day it counts, what it says and how much of it is in the value.
pub const Entry = struct { transaction: Id, day: date.Date, description: []const u8, value: Money };

/// What a value is: the path of its account ("Despesas › Moradia"), the value, and its transactions, the latest first.
pub const Detail = struct { title: []const u8, value: Money, entries: []const Entry };

/// Reads `ledger` and changes nothing.
pub const OverviewUseCase = struct {
    ledger: *const Ledger,

    pub const home = overview_use_case.home;
    pub const evolution = overview_use_case.evolution;
    pub const detail = overview_use_case.detail;
};

/// The months the average is of: from the first with any movement in a root to the last gone by.
pub const Window = struct {
    first: usize,
    end: usize,
};
