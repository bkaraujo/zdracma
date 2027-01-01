//! The root of everything of one owner. The methods of `Ledger` are in `book.zig`.
const date = @import("commons/time.zig").date;
const book = @import("domain/ledger/book.zig");
const budgets = @import("domain/ledger/budgets/types.zig");
const charts = @import("domain/ledger/chart/types.zig");
const projects = @import("domain/ledger/projects/types.zig");
const rules = @import("domain/ledger/rules/types.zig");
const store = @import("domain/ledger/transaction/types.zig");
const Id = @import("domain/shared.zig").id.Id;
const Money = @import("domain/shared.zig").money.Money;

/// What an account moved in a month and held at the end of it, its own legs only, as the storage keeps it.
pub const MonthTotal = struct {
    account: Id,
    month: date.YearMonth,
    /// The realized.
    incoming: Money = .zero,
    outgoing: Money = .zero,
    /// What is only planned.
    planned_incoming: Money = .zero,
    planned_outgoing: Money = .zero,
    /// What the installments of purchases bring into it, the reversed ones aside.
    installments: Money = .zero,
    /// Incoming less outgoing since the first month: the realized, and with the planned.
    balance: Money = .zero,
    balance_planned: Money = .zero,
};

/// A ledger in memory. Owns all it has but `totals`.
pub const Ledger = struct {
    id: Id,
    chart: charts.Chart,
    transactions: store.Transactions,
    budgets: budgets.Budgets,
    projects: projects.Projects,
    rules: rules.Rules,
    /// The last month closed.
    closed: ?date.YearMonth = null,
    /// What the storage already added up, in a ledger read only for what a screen shows: the months the screen is of, and
    /// of each account the last one before them, for what it held as they begin. Its `transactions` are then only those
    /// the screen lists. None in any other, whose legs are added up. Not owned.
    totals: ?[]const MonthTotal = null,

    pub const init = book.init;
    pub const deinit = book.deinit;
    pub const close = book.close;
    pub const isClosed = book.isClosed;
};
