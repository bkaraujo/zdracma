//! The types of `screens/reports`.
const planning = @import("application/budget.zig").planning;
const entries = @import("application/entries.zig");
const drawers = @import("application/entries.zig").drawer;
const records = @import("application/records.zig");
const overview = @import("application/reporting.zig").overview;
const worth = @import("application/reporting.zig").worth;
const date = @import("commons/time.zig").date;
const statements = @import("domain/ledger.zig").statement;
const Id = @import("domain/shared.zig").id.Id;

/// A report of a year, as seen on `today`.
pub const Yearly = struct { year: u16, today: date.Date };

/// Evolução of a year, with the planned counted too or not.
pub const Planned = struct { year: u16, today: date.Date, planned: bool };

/// What a screen asks; each one is answered by the `Report` of the same name.
pub const Request = union(enum) {
    /// Início: `span` months up to `today`'s.
    home: struct { today: date.Date, span: u16 },
    /// Evolução of every account.
    evolution: Planned,
    /// What a value of Evolução is made of; no account for the result.
    value: struct { year: u16, today: date.Date, account: ?Id, column: u8, planned: bool },
    net_worth: Yearly,
    /// The memória de cálculo of a value of Patrimônio.
    memory: struct { year: u16, today: date.Date, account: Id, column: u8 },
    budget: Yearly,
    /// Extrato of a month.
    statement: Extract,
    installments: date.YearMonth,
    /// Plano de contas, with the balances of the end of `day`.
    chart: date.Date,
    projects,
    project: Id,
    /// The drawer of an entry.
    entry: Id,
};

/// `checked`: the accounts counted, none for those of their type; `picks` tells one choice from another.
pub const Extract = struct { month: date.YearMonth, show: statements.Show, checked: ?[]const Id = null, picks: u32 = 0 };

/// The answer to the `Request` of the same name.
pub const Report = union(enum) {
    home: overview.Home,
    evolution: overview.Evolution,
    value: overview.Detail,
    net_worth: worth.NetWorth,
    memory: worth.Memory,
    budget: planning.Budget,
    statement: entries.Statement,
    installments: entries.Installments,
    chart: records.Chart,
    projects: records.Projects,
    /// None when there is no such project.
    project: ?records.Project,
    /// None when there is no such entry.
    entry: ?drawers.Sheet,
};
