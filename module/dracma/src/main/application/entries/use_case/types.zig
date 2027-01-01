//! The types of `entries/use_case`. The functions are in the other files of the directory; a type names the ones that
//! are its methods.
const entries_use_case = @import("application/entries/use_case/entries_use_case.zig");
const date = @import("commons/time.zig").date;
const ledgers = @import("domain/ledger.zig");
const Ledger = ledgers.Ledger;
const statements = @import("domain/ledger.zig").statement;
const Money = @import("domain/shared.zig").money.Money;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// The groups of the accounts of the Extrato, in their order.
pub const Group = enum { bank, credit, broker };

/// An account to check in the Extrato; `checked` when its lines are in the statement shown.
pub const StatementAccount = struct { id: Id, name: []const u8, group: Group, checked: bool };

/// A line of the Extrato: the day of its first leg in the month, the accounts checked it moves, the path of the other
/// side ("Despesas › Moradia › Aluguel"), its name, what it does to the balance, and which installment.
pub const Line = struct {
    transaction: Id,
    day: date.Date,
    accounts: []const u8,
    path: []const u8,
    name: []const u8,
    value: Money,
    /// What the legs of the month move, for a line that changes no balance of the accounts checked.
    gross: Money,
    planned: bool,
    /// Of the installment of the month, and of all; 0 when it is no purchase in installments.
    number: u16 = 0,
    count: u16 = 0,
    /// The name the file of the bank gave it, which the search finds too; empty when typed.
    original: []const u8 = "",
};

/// The accounts with a statement, by group; the figures of those checked (none when none is); the lines counted that
/// have the search.
pub const Statement = struct {
    accounts: []const StatementAccount,
    figures: ?statements.Figures,
    lines: []const Line,
};

/// What the Extrato asks for.
pub const StatementSpec = struct {
    month: date.YearMonth,
    show: statements.Show = .both,
    /// The accounts checked; none for those of their type (the banks).
    checked: ?[]const Id = null,
    search: []const u8 = "",
};

/// A purchase in installments seen from the month: the installment that counts in it (its value and the day it is due),
/// how far it went (hundredths of a percent), what the purchase cost, what is left and its months.
pub const Purchase = struct {
    transaction: Id,
    name: []const u8,
    card: []const u8,
    number: u16,
    count: u16,
    progress: u32,
    value: Money,
    total: Money,
    remaining: Money,
    first: date.YearMonth,
    last: date.YearMonth,
    due: date.Date,
};

/// What a card takes in the month: its installments, how many end in it, and the last day one is due.
pub const CardTotal = struct { card: []const u8, total: Money, count: u16 = 0, ending: u16 = 0, due: date.Date };

/// A bar of Parcelamentos: what the installments of a month add up to.
pub const MonthTotal = struct { month: date.YearMonth, total: Money };

/// The sums of the purchases shown.
pub const Sums = struct { value: Money = .zero, total: Money = .zero, remaining: Money = .zero };

/// How many months the bars of Parcelamentos show, the month first.
pub const ahead = 9;

/// Parcelamentos of a month. Only `purchases` and `sums` follow the search; the rest counts every purchase.
pub const Installments = struct {
    total: Money,
    remaining: Money,
    /// The purchases that have an installment in the month.
    count: u16,
    /// The month of the last installment left; none when none is left.
    last: ?date.YearMonth,
    cards: []const CardTotal,
    months: [ahead]MonthTotal,
    /// Those that have the search, and their sums.
    purchases: []const Purchase,
    sums: Sums,
};

/// An account to pick, as the lists show it: its name, under its groups by `depth`; one that is not `pickable` only
/// shows where the others are.
pub const Choice = struct { id: Id, name: []const u8, depth: u8, pickable: bool = true };

/// What Lançar sends: a saída leaves `account` for `category`, an entrada comes from `category` into `account`.
pub const Launch = struct {
    id: Id,
    income: bool = false,
    description: []const u8,
    note: []const u8 = "",
    cents: i64,
    day: date.Date,
    /// 1 (or 0) for none.
    installments: u16 = 1,
    realized: bool = true,
    account: ?Id = null,
    category: ?Id = null,
};

/// Reads `ledger` and changes nothing.
pub const EntriesUseCase = struct {
    ledger: *const Ledger,

    pub const name = entries_use_case.name;
    pub const path = entries_use_case.path;
    pub const statementAccounts = entries_use_case.statementAccounts;
    pub const statement = entries_use_case.statement;
    pub const installments = entries_use_case.installments;
    pub const choices = entries_use_case.choices;
};

pub const LaunchOutcome = @import("domain/shared.zig").refusal.Outcome(@import("domain/ledger.zig").transaction.creation.CreateSpec);
