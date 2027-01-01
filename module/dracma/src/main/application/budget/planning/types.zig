//! The types of `budget/planning`. The functions are in the other files of the directory; a type names the ones that
//! are its methods.
const planning_use_case = @import("application/budget/planning/planning_use_case.zig");
const ledgers = @import("domain/ledger.zig");
const Ledger = ledgers.Ledger;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;
const Money = money.Money;

/// A row of an account without subaccounts, which takes values; of a group, which adds up its own; the root of Despesas,
/// a title over its groups.
pub const Kind = enum { leaf, group, title };

/// A line of the table of Orçamento; a group has the sums of the accounts under it.
pub const Row = struct {
    id: Id,
    name: []const u8,
    depth: u8,
    kind: Kind,
    /// Of a group right under Despesas, as Plano de contas numbers them; 0 for the others.
    color: u32,
    months: [12]Money,
    total: Money,
    /// What was realized in the year before.
    before: Money,
};

/// Orçamento of a year. Only `rows` follows the search; the figures count every account.
pub const Budget = struct {
    year: u16,
    /// In the tree's order, Receitas then Despesas: the ones that have the search, and their groups.
    rows: []const Row,
    /// Income less expense, month by month; its total and that of the year before.
    result: [12]Money,
    total: Money,
    before: Money,
    income: Money,
    income_average: Money,
    expense: Money,
    expense_average: Money,
    /// The result in hundredths of a percent of the income; 0 without income.
    percent: i64,
    /// What was realized of Despesas in the year, and its share of what was planned, in hundredths of a percent.
    realized: Money = .zero,
    realized_share: i64 = 0,
};

/// The value of a month of an account; with `following`, of the months after it too. Zero takes the month out.
pub const Cell = struct { year: u16, account: Id, month: u8, amount: Money, following: bool };

/// Reads `ledger` and changes nothing: a change comes back as the budget to be saved.
pub const PlanningUseCase = struct {
    ledger: *const Ledger,

    pub const budget = planning_use_case.budget;
    pub const cell = planning_use_case.cell;
    pub const copied = planning_use_case.copied;
};
