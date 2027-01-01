//! The types of `records/use_case`. The functions are in the other files of the directory; a type names the ones that
//! are its methods.
const figures = @import("application/records/use_case/figures.zig");
const item_of = @import("application/records/use_case/item.zig");
const project_of = @import("application/records/use_case/project.zig");
const records_use_case = @import("application/records/use_case/records_use_case.zig");
const date = @import("commons/time.zig").date;
const ledgers = @import("domain/ledger.zig");
const Ledger = ledgers.Ledger;
const kinds = @import("domain/ledger.zig").kind;
const stores = @import("domain/ledger.zig").projects;
const Money = @import("domain/shared.zig").money.Money;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// A row of Plano de contas: under its groups by `depth`, its type, its balance at the end of the day when it has a
/// statement, and the types of the accounts it can hold (a bit for each `kinds.Type`, none for an account of money).
pub const Row = struct {
    id: Id,
    name: []const u8,
    depth: u8,
    type: kinds.Type,
    root: bool,
    inactive: bool,
    groups: bool,
    balance: ?Money,
    holds: u32,
    /// Whether an account under it would still be within the levels a chart may have.
    room: bool,
    /// 1 and up for the groups right under Despesas, which the screens tell apart by color; 0 for the others.
    color: u32,
};

/// The accounts of money under Ativo or Passivo: what they add up to, how many, and how many are inactive.
pub const Side = struct { total: Money = .zero, count: u32 = 0, inactive: u32 = 0 };

/// Plano de contas at the end of a day.
pub const Chart = struct {
    /// The day of the balances.
    day: date.Date,
    /// In the tree's order: the ones that have the search, and their groups.
    rows: []const Row,
    assets: Side,
    liabilities: Side,
};

/// A project in the list: how far it went, hundredths of a percent of what it expects (more than 10000 past it).
pub const ProjectCard = struct { id: Id, name: []const u8, progress: u32 };

/// A group of projects, by name; the projects of no group come last, under a group with no id.
pub const ProjectGroup = struct { id: ?Id, name: []const u8, projects: []const ProjectCard };

/// A project archived `on` that day; `group` is the name of its group.
pub const ArchivedProject = struct { id: Id, name: []const u8, group: []const u8, on: date.Date };

/// The list of Projetos: the open ones by group, and the archived apart.
pub const Projects = struct {
    groups: []const ProjectGroup,
    archived: []const ArchivedProject,
    /// Every group, for the lists that pick one, by name.
    all_groups: []const stores.Group,
};

/// What a project spent under a group of Despesas, and what it expected there.
pub const Spend = struct {
    name: []const u8,
    color: u32,
    expected: Money,
    used: Money,
    progress: u32,

    pub const balance = figures.balance;
};

/// An item with its account and what was used of it.
pub const Item = struct {
    id: Id,
    account: Id,
    description: []const u8,
    category: []const u8,
    color: u32,
    expected: Money,
    used: Money,
    entries: u32,

    pub const balance = item_of.balance;
};

/// A project: its figures, what it spent by group of Despesas and its items.
pub const Project = struct {
    id: Id,
    name: []const u8,
    group: ?Id,
    group_name: []const u8,
    archived: ?date.Date,
    expected: Money,
    used: Money,
    progress: u32,
    /// Its items with transactions.
    touched: u32,
    /// The transactions on its items, each once.
    transactions: u32,
    spends: []const Spend,
    items: []const Item,

    pub const balance = project_of.balance;
};

/// Reads `ledger` and changes nothing.
pub const RecordsUseCase = struct {
    ledger: *const Ledger,

    pub const chart = records_use_case.chart;
    pub const projects = records_use_case.projects;
    pub const project = records_use_case.project;
    pub const colorOf = records_use_case.colorOf;
    pub const shownOf = records_use_case.shownOf;
};
