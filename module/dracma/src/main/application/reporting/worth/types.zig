//! The types of `reporting/worth`. The functions are in the other files of the directory; a type names the ones that
//! are its methods.
const overview = @import("application/reporting/overview.zig");
const worth_use_case = @import("application/reporting/worth/worth_use_case.zig");
const ledgers = @import("domain/ledger.zig");
const Ledger = ledgers.Ledger;
const Money = @import("domain/shared.zig").money.Money;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// A root (Ativo or Passivo), an account under one, or the net worth.
pub const Kind = enum { group, account, total };

/// A line of the table of Patrimônio.
pub const Row = struct {
    /// None for the net worth.
    id: ?Id,
    name: []const u8,
    depth: u8,
    kind: Kind,
    /// 1 and up for the accounts right under Ativo, which the screen tells apart by color; 0 for the others.
    color: u32,
    balances: [12]Money,
    /// From the balance of January to that of December.
    variation: Money,
    /// Of Passivo: the balances add to the net worth, so a debt is negative.
    liability: bool = false,
};

/// A part of the assets at the end of the month of the figures; `share` in hundredths of a percent.
pub const Part = struct { name: []const u8, color: u32, balance: Money, share: i64 };

/// Patrimônio of a year. Only `rows` follows the search; the figures count every account.
pub const NetWorth = struct {
    year: u16,
    /// The month of the figures, 0 to 11.
    last: u8,
    /// In the tree's order, the ones that have the search and their groups; the net worth last.
    rows: []const Row,
    /// At the end of each month.
    worth: [12]Money,
    assets: Money,
    /// What the assets changed since the year began.
    assets_change: Money,
    liabilities: Money,
    /// What the net worth changed in the month of the figures.
    month_change: Money,
    /// Before the year, and what it grew since; `growth` in hundredths of a percent of it (none without it).
    previous: Money,
    grown: Money,
    growth: ?i64,
    parts: []const Part,
};

/// A value of the table: its row (none for the net worth) and its column (0 to 11 a month, 12 the change). With `plain`,
/// as the desktop shows it: a debt as it is owed, the months named "Ago/26" and each entry with its installment.
pub const Asked = struct { year: u16, account: ?Id, column: u8, plain: bool = false };

/// A line of the memória de cálculo; `strong` marks the one the others lead to.
pub const Line = struct { label: []const u8, value: Money, strong: bool = false };

/// The memória de cálculo of a value: how it is reached, and its transactions (none for the net worth).
pub const Memory = struct { title: []const u8, lines: []const Line, entries: []const overview.Entry };

/// Reads `ledger` and changes nothing.
pub const WorthUseCase = struct {
    ledger: *const Ledger,

    pub const netWorth = worth_use_case.netWorth;
    pub const memory = worth_use_case.memory;
};
