//! The messages of the screens the server computes (Extrato, Parcelamentos, Lançar, Plano de contas, Projetos and
//! Orçamento), in Protocol Buffers
//! (`commons/protobuf.zig`): what a screen shows comes ready from the server, and the client only draws it. Ids travel as
//! their 16 bytes, money as cents, a day as days since 1970-01-01. Every default is the zero of its type, as the wire
//! leaves it out.
const std = @import("std");
const Allocator = std.mem.Allocator;

const entries = @import("application/usecases/entries_use_case.zig");
const planning = @import("application/usecases/planning_use_case.zig");
const records = @import("application/usecases/records_use_case.zig");
const statements = @import("domain/ledger/statement.zig");
const date = @import("domain/shared/date.zig");

/// An id on the wire: its 16 bytes.
const Id = [16]u8;

/// The group of an account of the Extrato: Banco (and dinheiro), Cartão de crédito, Corretora.
pub const Group = enum(u32) { bank = 0, credit = 1, broker = 2 };

/// What the Extrato counts: the realized, all, or the planned.
pub const Show = enum(u32) { both = 0, realized = 1, planned = 2 };

/// An account with a statement, to check in the Extrato.
pub const StatementAccount = struct {
    id: Id = @splat(0),
    name: []const u8 = "",
    group: Group = .bank,
    checked: bool = false,
    pub const protobuf = .{ .id = 1, .name = .{ 2, .string }, .group = 3, .checked = 4 };
};

/// Saldo inicial, entradas, saídas (negative) and saldo final.
pub const Figures = struct {
    opening: i64 = 0,
    increases: i64 = 0,
    decreases: i64 = 0,
    closing: i64 = 0,
    pub const protobuf = .{ .opening = .{ 1, .sint }, .increases = .{ 2, .sint }, .decreases = .{ 3, .sint }, .closing = .{ 4, .sint } };
};

/// A line of the Extrato: the accounts checked it moves, the path of the other side ("Despesas › Moradia › Aluguel"),
/// its name and what it does to the balance. For a purchase in installments, `number` of `count`.
pub const Line = struct {
    transaction: Id = @splat(0),
    day: i32 = 0,
    accounts: []const u8 = "",
    path: []const u8 = "",
    name: []const u8 = "",
    value: i64 = 0,
    planned: bool = false,
    /// 0 when it is no purchase in installments.
    number: u32 = 0,
    count: u32 = 0,
    /// What the legs of the month move, shown when `value` is 0.
    gross: i64 = 0,
    /// The name the file of the bank gave it, for the search of the desktop.
    original: []const u8 = "",
    pub const protobuf = .{
        .transaction = 1, .day = .{ 2, .sint }, .accounts = .{ 3, .string }, .path = .{ 4, .string }, .name = .{ 5, .string },
        .value = .{ 6, .sint }, .planned = 7, .number = 8, .count = 9, .gross = .{ 10, .sint }, .original = .{ 11, .string },
    };
};

/// The Extrato of a month: no figures when no account is checked.
pub const Statement = struct {
    accounts: []const StatementAccount = &.{},
    figures: ?Figures = null,
    lines: []const Line = &.{},
    pub const protobuf = .{ .accounts = 1, .figures = 2, .lines = 3 };
};

/// A month of a year, 1 to 12.
pub const Month = struct {
    year: u32 = 0,
    month: u32 = 0,
    pub const protobuf = .{ .year = 1, .month = 2 };

    fn of(month: date.YearMonth) Month {
        return .{ .year = month.year, .month = month.month };
    }
};

/// A purchase in installments seen from a month; `progress` in hundredths of a percent (3000 is 30,00%).
pub const Purchase = struct {
    transaction: Id = @splat(0),
    name: []const u8 = "",
    card: []const u8 = "",
    number: u32 = 0,
    count: u32 = 0,
    value: i64 = 0,
    remaining: i64 = 0,
    progress: u32 = 0,
    total: i64 = 0,
    first: ?Month = null,
    last: ?Month = null,
    due: i32 = 0,
    pub const protobuf = .{
        .transaction = 1, .name = .{ 2, .string }, .card = .{ 3, .string }, .number = 4, .count = 5, .value = .{ 6, .sint },
        .remaining = .{ 7, .sint }, .progress = 8, .total = .{ 9, .sint }, .first = 10, .last = 11, .due = .{ 12, .sint },
    };
};

/// What a card takes in the month: how many installments, how many end in it, and the last day one is due.
pub const CardTotal = struct {
    card: []const u8 = "",
    total: i64 = 0,
    count: u32 = 0,
    ending: u32 = 0,
    due: i32 = 0,
    pub const protobuf = .{ .card = .{ 1, .string }, .total = .{ 2, .sint }, .count = 3, .ending = 4, .due = .{ 5, .sint } };
};

/// The sums of the purchases shown.
pub const Sums = struct {
    value: i64 = 0,
    total: i64 = 0,
    remaining: i64 = 0,
    pub const protobuf = .{ .value = .{ 1, .sint }, .total = .{ 2, .sint }, .remaining = .{ 3, .sint } };
};

/// What the installments of a month add up to.
pub const MonthTotal = struct {
    year: u32 = 0,
    month: u32 = 0,
    total: i64 = 0,
    pub const protobuf = .{ .year = 1, .month = 2, .total = .{ 3, .sint } };
};

/// Parcelamentos of a month: its totals, by card, the months ahead (the month first) and the purchases.
pub const Installments = struct {
    total: i64 = 0,
    remaining: i64 = 0,
    cards: []const CardTotal = &.{},
    months: []const MonthTotal = &.{},
    purchases: []const Purchase = &.{},
    /// The purchases with an installment in the month.
    count: u32 = 0,
    /// The month of the last installment left; none when none is.
    last: ?Month = null,
    sums: ?Sums = null,
    pub const protobuf = .{
        .total = .{ 1, .sint }, .remaining = .{ 2, .sint }, .cards = 3, .months = 4, .purchases = 5, .count = 6, .last = 7, .sums = 8,
    };
};

/// An account to pick, under its groups by `depth`.
pub const Choice = struct {
    id: Id = @splat(0),
    name: []const u8 = "",
    depth: u32 = 0,
    pickable: bool = false,
    pub const protobuf = .{ .id = 1, .name = .{ 2, .string }, .depth = 3, .pickable = 4 };
};

/// The accounts Lançar picks from, in the order the lists show them.
pub const Choices = struct {
    accounts: []const Choice = &.{},
    pub const protobuf = .{ .accounts = 1 };
};

/// Lançar: a saída leaves `account` for `category`; an entrada (`income`) comes from `category` into `account`.
pub const Launch = struct {
    income: bool = false,
    description: []const u8 = "",
    note: []const u8 = "",
    cents: i64 = 0,
    day: i32 = 0,
    /// 0 or 1 for none.
    installments: u32 = 0,
    realized: bool = false,
    account: ?Id = null,
    category: ?Id = null,
    pub const protobuf = .{
        .income = 1, .description = .{ 2, .string }, .note = .{ 3, .string }, .cents = .{ 4, .sint }, .day = .{ 5, .sint },
        .installments = 6, .realized = 7, .account = 8, .category = 9,
    };
};

pub const View = @import("infrastructure/http/wire/view_wire.zig").View;

/// The transaction written, and what the screens the client named show with it (`http/server/kept_views.zig`).
pub const Launched = struct {
    transaction: Id = @splat(0),
    views: []const View = &.{},
    pub const protobuf = .{ .transaction = 1, .views = 2 };
};

/// The type of an account, in the order of the domain's: a bit of `ChartRow.holds` each.
pub const AccountType = enum(u32) { bank = 0, cash = 1, credit = 2, broker = 3, asset = 4, liability = 5, equity = 6, expense = 7, income = 8 };

/// A row of Plano de contas; `balance` only for an account of money; `holds` the types it can hold, a bit each; `room`
/// when the levels let an account go under it.
pub const ChartRow = struct {
    id: Id = @splat(0),
    name: []const u8 = "",
    depth: u32 = 0,
    type: AccountType = .bank,
    root: bool = false,
    inactive: bool = false,
    groups: bool = false,
    balance: ?i64 = null,
    holds: u32 = 0,
    color: u32 = 0,
    room: bool = false,
    pub const protobuf = .{
        .id = 1, .name = .{ 2, .string }, .depth = 3, .type = 4, .root = 5, .inactive = 6, .groups = 7, .balance = .{ 8, .sint },
        .holds = 9, .color = 10, .room = 11,
    };
};

/// The accounts of money under Ativo or under Passivo: their sum, how many, how many inactive.
pub const Side = struct {
    total: i64 = 0,
    count: u32 = 0,
    inactive: u32 = 0,
    pub const protobuf = .{ .total = .{ 1, .sint }, .count = 2, .inactive = 3 };
};

/// Plano de contas: the day of the balances, the rows, and the sums of Ativo and Passivo.
pub const Chart = struct {
    day: i32 = 0,
    rows: []const ChartRow = &.{},
    assets: ?Side = null,
    liabilities: ?Side = null,
    /// Patrimônio líquido: Ativo less Passivo.
    net: i64 = 0,
    pub const protobuf = .{ .day = .{ 1, .sint }, .rows = 2, .assets = 3, .liabilities = 4, .net = .{ 5, .sint } };
};

/// Nova conta, or an account changed: its name, type and group (none for a root).
pub const AccountSpec = struct {
    name: []const u8 = "",
    type: AccountType = .bank,
    parent: ?Id = null,
    pub const protobuf = .{ .name = .{ 1, .string }, .type = 2, .parent = 3 };
};

/// Whether the account is to be inactive, or active again.
pub const Inactive = struct {
    inactive: bool = false,
    pub const protobuf = .{ .inactive = 1 };
};

/// The month closed; zero in both while none is.
pub const Closed = struct {
    month: u32 = 0,
    year: u32 = 0,
    pub const protobuf = .{ .month = 1, .year = 2 };
};

/// What was written: its id, and the views as in `Launched`.
pub const Done = struct {
    id: Id = @splat(0),
    views: []const View = &.{},
    pub const protobuf = .{ .id = 1, .views = 2 };
};

/// A project in the list, and how far it went.
pub const ProjectCard = struct {
    id: Id = @splat(0),
    name: []const u8 = "",
    /// Hundredths of a percent of what it expects (past 10000 when it spent more).
    progress: u32 = 0,
    pub const protobuf = .{ .id = 1, .name = .{ 2, .string }, .progress = 3 };
};

/// A group of projects; the projects of no group come last, with no id.
pub const ProjectGroup = struct {
    id: ?Id = null,
    name: []const u8 = "",
    projects: []const ProjectCard = &.{},
    pub const protobuf = .{ .id = 1, .name = .{ 2, .string }, .projects = 3 };
};

/// A project archived: the name of its group, and the day it was archived.
pub const ArchivedProject = struct {
    id: Id = @splat(0),
    name: []const u8 = "",
    group: []const u8 = "",
    on: i32 = 0,
    pub const protobuf = .{ .id = 1, .name = .{ 2, .string }, .group = .{ 3, .string }, .on = .{ 4, .sint } };
};

/// A group to pick for a project.
pub const GroupChoice = struct {
    id: Id = @splat(0),
    name: []const u8 = "",
    pub const protobuf = .{ .id = 1, .name = .{ 2, .string } };
};

/// Projetos: the open projects by group, the archived ones, and every group to pick from.
pub const Projects = struct {
    groups: []const ProjectGroup = &.{},
    archived: []const ArchivedProject = &.{},
    choices: []const GroupChoice = &.{},
    pub const protobuf = .{ .groups = 1, .archived = 2, .choices = 3 };
};

/// What a project spent under a group of Despesas, and what it expected there; `progress` in hundredths of a percent.
pub const Spend = struct {
    name: []const u8 = "",
    color: u32 = 0,
    expected: i64 = 0,
    used: i64 = 0,
    progress: u32 = 0,
    /// What is left: expected less used.
    balance: i64 = 0,
    pub const protobuf = .{
        .name = .{ 1, .string }, .color = 2, .expected = .{ 3, .sint }, .used = .{ 4, .sint }, .progress = 5, .balance = .{ 6, .sint },
    };
};

/// An item of a project: what it expects and what was used of it, in how many `entries`; `category` is its `account`
/// under its groups ("Moradia · Manutenção").
pub const ProjectItem = struct {
    id: Id = @splat(0),
    description: []const u8 = "",
    category: []const u8 = "",
    color: u32 = 0,
    expected: i64 = 0,
    used: i64 = 0,
    entries: u32 = 0,
    account: Id = @splat(0),
    pub const protobuf = .{
        .id = 1, .description = .{ 2, .string }, .category = .{ 3, .string }, .color = 4, .expected = .{ 5, .sint }, .used = .{ 6, .sint },
        .entries = 7, .account = 8,
    };
};

/// A project: none of `archived` while it is open.
pub const Project = struct {
    id: Id = @splat(0),
    name: []const u8 = "",
    group: ?Id = null,
    group_name: []const u8 = "",
    archived: ?i32 = null,
    expected: i64 = 0,
    used: i64 = 0,
    progress: u32 = 0,
    touched: u32 = 0,
    spends: []const Spend = &.{},
    items: []const ProjectItem = &.{},
    /// What is left: expected less used.
    balance: i64 = 0,
    /// The transactions on its items, each once.
    transactions: u32 = 0,
    pub const protobuf = .{
        .id = 1, .name = .{ 2, .string }, .group = 3, .group_name = .{ 4, .string }, .archived = .{ 5, .sint }, .expected = .{ 6, .sint },
        .used = .{ 7, .sint }, .progress = 8, .touched = 9, .spends = 10, .items = 11, .balance = .{ 12, .sint },
        .transactions = 13,
    };
};

/// Novo projeto, or its new name and group (none for no group).
pub const ProjectSpec = struct {
    name: []const u8 = "",
    group: ?Id = null,
    pub const protobuf = .{ .name = .{ 1, .string }, .group = 2 };
};

/// Novo grupo: its name.
pub const GroupSpec = struct {
    name: []const u8 = "",
    pub const protobuf = .{ .name = .{ 1, .string } };
};

/// Novo item: what it is, the account of its category and what it expects.
pub const ItemSpec = struct {
    description: []const u8 = "",
    account: ?Id = null,
    expected: i64 = 0,
    pub const protobuf = .{ .description = .{ 1, .string }, .account = 2, .expected = .{ 3, .sint } };
};

/// Arquivar on `day`, or Reabrir.
pub const Archive = struct {
    archived: bool = false,
    day: i32 = 0,
    pub const protobuf = .{ .archived = 1, .day = .{ 2, .sint } };
};

/// What a row of Orçamento is: an account without subaccounts, which takes values; a group, which adds up its own; the
/// root of Despesas, a title.
pub const BudgetKind = enum(u32) { leaf = 0, group = 1, title = 2 };

/// A row of Orçamento: the twelve months, the year's total and what was realized the year before.
pub const BudgetRow = struct {
    id: Id = @splat(0),
    name: []const u8 = "",
    depth: u32 = 0,
    kind: BudgetKind = .leaf,
    color: u32 = 0,
    months: []const i64 = &.{},
    total: i64 = 0,
    before: i64 = 0,
    pub const protobuf = .{
        .id = 1, .name = .{ 2, .string }, .depth = 3, .kind = 4, .color = 5, .months = .{ 6, .sint }, .total = .{ 7, .sint },
        .before = .{ 8, .sint },
    };
};

/// Orçamento of a year: its rows, the result (income less expense) by month with its total and that of the year before,
/// and the cards; `percent` is the result in hundredths of a percent of the income.
pub const Budget = struct {
    year: u32 = 0,
    rows: []const BudgetRow = &.{},
    result: []const i64 = &.{},
    total: i64 = 0,
    before: i64 = 0,
    income: i64 = 0,
    income_average: i64 = 0,
    expense: i64 = 0,
    expense_average: i64 = 0,
    percent: i64 = 0,
    realized: i64 = 0,
    realized_share: i64 = 0,
    pub const protobuf = .{
        .year = 1, .rows = 2, .result = .{ 3, .sint }, .total = .{ 4, .sint }, .before = .{ 5, .sint }, .income = .{ 6, .sint },
        .income_average = .{ 7, .sint }, .expense = .{ 8, .sint }, .expense_average = .{ 9, .sint }, .percent = .{ 10, .sint },
        .realized = .{ 11, .sint }, .realized_share = .{ 12, .sint },
    };
};

/// A month of an account of Orçamento (1 to 12); with `following`, the months after it too. Zero takes them out.
pub const BudgetCell = struct {
    account: Id = @splat(0),
    month: u32 = 0,
    amount: i64 = 0,
    following: bool = false,
    pub const protobuf = .{ .account = 1, .month = 2, .amount = .{ 3, .sint }, .following = 4 };
};

// To the wire.

pub fn projectsOf(scratch: Allocator, found: records.Projects) Allocator.Error!Projects {
    const groups = try scratch.alloc(ProjectGroup, found.groups.len);
    for (groups, found.groups) |*slot, group| {
        const cards = try scratch.alloc(ProjectCard, group.projects.len);
        for (cards, group.projects) |*card, each| card.* = .{ .id = each.id, .name = each.name, .progress = each.progress };
        slot.* = .{ .id = group.id, .name = group.name, .projects = cards };
    }
    const archived = try scratch.alloc(ArchivedProject, found.archived.len);
    for (archived, found.archived) |*slot, each| slot.* = .{ .id = each.id, .name = each.name, .group = each.group, .on = date.serial(each.on) };
    const choices = try scratch.alloc(GroupChoice, found.all_groups.len);
    for (choices, found.all_groups) |*slot, group| slot.* = .{ .id = group.id, .name = group.name };
    return .{ .groups = groups, .archived = archived, .choices = choices };
}

pub fn projectOf(scratch: Allocator, found: records.Project) Allocator.Error!Project {
    const spends = try scratch.alloc(Spend, found.spends.len);
    for (spends, found.spends) |*slot, each| slot.* = .{
        .name = each.name,
        .color = each.color,
        .expected = each.expected.cents,
        .used = each.used.cents,
        .progress = each.progress,
        .balance = each.expected.minus(each.used).cents,
    };
    const items = try scratch.alloc(ProjectItem, found.items.len);
    for (items, found.items) |*slot, each| slot.* = .{
        .id = each.id,
        .description = each.description,
        .category = each.category,
        .color = each.color,
        .expected = each.expected.cents,
        .used = each.used.cents,
        .entries = each.entries,
        .account = each.account,
    };
    return .{
        .id = found.id,
        .name = found.name,
        .group = found.group,
        .group_name = found.group_name,
        .archived = if (found.archived) |on| date.serial(on) else null,
        .expected = found.expected.cents,
        .used = found.used.cents,
        .progress = found.progress,
        .touched = found.touched,
        .spends = spends,
        .items = items,
        .balance = found.expected.minus(found.used).cents,
        .transactions = found.transactions,
    };
}

pub fn chartOf(scratch: Allocator, found: records.Chart) Allocator.Error!Chart {
    const rows = try scratch.alloc(ChartRow, found.rows.len);
    for (rows, found.rows) |*slot, row| slot.* = .{
        .id = row.id,
        .name = row.name,
        .depth = row.depth,
        .type = @enumFromInt(@intFromEnum(row.type)),
        .root = row.root,
        .inactive = row.inactive,
        .groups = row.groups,
        .balance = if (row.balance) |balance| balance.cents else null,
        .holds = row.holds,
        .color = row.color,
        .room = row.room,
    };
    return .{
        .day = date.serial(found.day),
        .rows = rows,
        .assets = sideOf(found.assets),
        .liabilities = sideOf(found.liabilities),
        .net = found.assets.total.plus(found.liabilities.total).cents,
    };
}

fn sideOf(side: records.Side) Side {
    return .{ .total = side.total.cents, .count = side.count, .inactive = side.inactive };
}

pub fn showOf(show: Show) statements.Show {
    return switch (show) {
        .both => .both,
        .realized => .realized,
        .planned => .planned,
    };
}

pub fn statementOf(scratch: Allocator, found: entries.Statement) Allocator.Error!Statement {
    const accounts = try scratch.alloc(StatementAccount, found.accounts.len);
    for (accounts, found.accounts) |*slot, account| {
        slot.* = .{ .id = account.id, .name = account.name, .group = groupOf(account.group), .checked = account.checked };
    }
    const lines = try scratch.alloc(Line, found.lines.len);
    for (lines, found.lines) |*slot, line| slot.* = .{
        .transaction = line.transaction,
        .day = date.serial(line.day),
        .accounts = line.accounts,
        .path = line.path,
        .name = line.name,
        .value = line.value.cents,
        .planned = line.planned,
        .number = line.number,
        .count = line.count,
        .gross = line.gross.cents,
        .original = line.original,
    };
    const figures: ?Figures = if (found.figures) |sums| .{
        .opening = sums.opening.cents,
        .increases = sums.increases.cents,
        .decreases = sums.decreases.cents,
        .closing = sums.closing().cents,
    } else null;
    return .{ .accounts = accounts, .figures = figures, .lines = lines };
}

fn groupOf(group: entries.Group) Group {
    return switch (group) {
        .bank => .bank,
        .credit => .credit,
        .broker => .broker,
    };
}

pub fn installmentsOf(scratch: Allocator, found: entries.Installments) Allocator.Error!Installments {
    const cards = try scratch.alloc(CardTotal, found.cards.len);
    for (cards, found.cards) |*slot, card| {
        slot.* = .{ .card = card.card, .total = card.total.cents, .count = card.count, .ending = card.ending, .due = date.serial(card.due) };
    }
    const months = try scratch.alloc(MonthTotal, found.months.len);
    for (months, found.months) |*slot, month| slot.* = .{ .year = month.month.year, .month = month.month.month, .total = month.total.cents };
    const purchases = try scratch.alloc(Purchase, found.purchases.len);
    for (purchases, found.purchases) |*slot, purchase| slot.* = .{
        .transaction = purchase.transaction,
        .name = purchase.name,
        .card = purchase.card,
        .number = purchase.number,
        .count = purchase.count,
        .value = purchase.value.cents,
        .remaining = purchase.remaining.cents,
        .progress = purchase.progress,
        .total = purchase.total.cents,
        .first = .of(purchase.first),
        .last = .of(purchase.last),
        .due = date.serial(purchase.due),
    };
    return .{
        .total = found.total.cents,
        .remaining = found.remaining.cents,
        .cards = cards,
        .months = months,
        .purchases = purchases,
        .count = found.count,
        .last = if (found.last) |last| .of(last) else null,
        .sums = .{ .value = found.sums.value.cents, .total = found.sums.total.cents, .remaining = found.sums.remaining.cents },
    };
}

pub fn choicesOf(scratch: Allocator, found: []const entries.Choice) Allocator.Error!Choices {
    const accounts = try scratch.alloc(Choice, found.len);
    for (accounts, found) |*slot, choice| {
        slot.* = .{ .id = choice.id, .name = choice.name, .depth = choice.depth, .pickable = choice.pickable };
    }
    return .{ .accounts = accounts };
}

pub fn budgetOf(scratch: Allocator, found: planning.Budget) Allocator.Error!Budget {
    const rows = try scratch.alloc(BudgetRow, found.rows.len);
    for (rows, found.rows) |*slot, row| slot.* = .{
        .id = row.id,
        .name = row.name,
        .depth = row.depth,
        .kind = @enumFromInt(@intFromEnum(row.kind)),
        .color = row.color,
        .months = try centsOf(scratch, &row.months),
        .total = row.total.cents,
        .before = row.before.cents,
    };
    return .{
        .year = found.year,
        .rows = rows,
        .result = try centsOf(scratch, &found.result),
        .total = found.total.cents,
        .before = found.before.cents,
        .income = found.income.cents,
        .income_average = found.income_average.cents,
        .expense = found.expense.cents,
        .expense_average = found.expense_average.cents,
        .percent = found.percent,
        .realized = found.realized.cents,
        .realized_share = found.realized_share,
    };
}

/// Orçamento as the client draws it; `error.Invalid` for what is not of the sizes a budget has.
pub fn budgetFrom(scratch: Allocator, sent: Budget) (Allocator.Error || error{Invalid})!planning.Budget {
    const rows = try scratch.alloc(planning.Row, sent.rows.len);
    for (rows, sent.rows) |*slot, row| slot.* = .{
        .id = row.id,
        .name = row.name,
        .depth = std.math.cast(u8, row.depth) orelse return error.Invalid,
        .kind = @enumFromInt(@intFromEnum(row.kind)),
        .color = row.color,
        .months = try monthsFrom(row.months),
        .total = .of(row.total),
        .before = .of(row.before),
    };
    return .{
        .year = std.math.cast(u16, sent.year) orelse return error.Invalid,
        .rows = rows,
        .result = try monthsFrom(sent.result),
        .total = .of(sent.total),
        .before = .of(sent.before),
        .income = .of(sent.income),
        .income_average = .of(sent.income_average),
        .expense = .of(sent.expense),
        .expense_average = .of(sent.expense_average),
        .percent = sent.percent,
        .realized = .of(sent.realized),
        .realized_share = sent.realized_share,
    };
}

fn monthsFrom(sent: []const i64) error{Invalid}![12]@import("domain/shared/money.zig").Money {
    var result: [12]@import("domain/shared/money.zig").Money = undefined;
    if (sent.len != result.len) return error.Invalid;
    for (&result, sent) |*slot, cents| slot.* = .of(cents);
    return result;
}

fn centsOf(scratch: Allocator, months: []const @import("domain/shared/money.zig").Money) Allocator.Error![]const i64 {
    const result = try scratch.alloc(i64, months.len);
    for (result, months) |*slot, month| slot.* = month.cents;
    return result;
}

// From the wire.

/// What Lançar asks, as the use case takes it; `error.Invalid` for a day that is no day or installments out of range.
pub fn launchFrom(launch: Launch, id: Id) error{Invalid}!entries.Launch {
    const ledger_wire = @import("infrastructure/http/wire/ledger_wire.zig");
    return .{
        .id = id,
        .income = launch.income,
        .description = launch.description,
        .note = launch.note,
        .cents = launch.cents,
        .day = try ledger_wire.day(launch.day),
        .installments = std.math.cast(u16, @max(launch.installments, 1)) orelse return error.Invalid,
        .realized = launch.realized,
        .account = launch.account,
        .category = launch.category,
    };
}

/// Extrato as the client draws it; `error.Invalid` for what is not of the sizes it has. Every one of these `From`
/// copies no text: it borrows from what was sent.
pub fn statementFrom(scratch: Allocator, sent: Statement) FromError!entries.Statement {
    const accounts = try scratch.alloc(entries.StatementAccount, sent.accounts.len);
    for (accounts, sent.accounts) |*slot, account| slot.* = .{
        .id = account.id,
        .name = account.name,
        .group = @enumFromInt(@intFromEnum(account.group)),
        .checked = account.checked,
    };
    const lines = try scratch.alloc(entries.Line, sent.lines.len);
    for (lines, sent.lines) |*slot, line| slot.* = .{
        .transaction = line.transaction,
        .day = try dayFrom(line.day),
        .accounts = line.accounts,
        .path = line.path,
        .name = line.name,
        .value = .of(line.value),
        .gross = .of(line.gross),
        .planned = line.planned,
        .number = try narrow(u16, line.number),
        .count = try narrow(u16, line.count),
        .original = line.original,
    };
    const figures: ?statements.Figures = if (sent.figures) |sums| .{
        .opening = .of(sums.opening),
        .increases = .of(sums.increases),
        .decreases = .of(sums.decreases),
    } else null;
    return .{ .accounts = accounts, .figures = figures, .lines = lines };
}

pub fn installmentsFrom(scratch: Allocator, sent: Installments) FromError!entries.Installments {
    const cards = try scratch.alloc(entries.CardTotal, sent.cards.len);
    for (cards, sent.cards) |*slot, card| slot.* = .{
        .card = card.card,
        .total = .of(card.total),
        .count = try narrow(u16, card.count),
        .ending = try narrow(u16, card.ending),
        .due = try dayFrom(card.due),
    };
    var months: [entries.ahead]entries.MonthTotal = undefined;
    if (sent.months.len != months.len) return error.Invalid;
    for (&months, sent.months) |*slot, month| slot.* = .{ .month = try monthFrom(month.year, month.month), .total = .of(month.total) };
    const purchases = try scratch.alloc(entries.Purchase, sent.purchases.len);
    for (purchases, sent.purchases) |*slot, purchase| slot.* = .{
        .transaction = purchase.transaction,
        .name = purchase.name,
        .card = purchase.card,
        .number = try narrow(u16, purchase.number),
        .count = try narrow(u16, purchase.count),
        .progress = purchase.progress,
        .value = .of(purchase.value),
        .total = .of(purchase.total),
        .remaining = .of(purchase.remaining),
        .first = try givenMonth(purchase.first orelse return error.Invalid),
        .last = try givenMonth(purchase.last orelse return error.Invalid),
        .due = try dayFrom(purchase.due),
    };
    const sums = sent.sums orelse Sums{};
    return .{
        .total = .of(sent.total),
        .remaining = .of(sent.remaining),
        .count = try narrow(u16, sent.count),
        .last = if (sent.last) |last| try givenMonth(last) else null,
        .cards = cards,
        .months = months,
        .purchases = purchases,
        .sums = .{ .value = .of(sums.value), .total = .of(sums.total), .remaining = .of(sums.remaining) },
    };
}

pub fn chartFrom(scratch: Allocator, sent: Chart) FromError!records.Chart {
    const kinds = @import("domain/ledger/kind.zig");
    const rows = try scratch.alloc(records.Row, sent.rows.len);
    for (rows, sent.rows) |*slot, row| slot.* = .{
        .id = row.id,
        .name = row.name,
        .depth = try narrow(u8, row.depth),
        .type = @as(kinds.Type, @enumFromInt(@intFromEnum(row.type))),
        .root = row.root,
        .inactive = row.inactive,
        .groups = row.groups,
        .balance = if (row.balance) |balance| .of(balance) else null,
        .holds = row.holds,
        .color = row.color,
        .room = row.room,
    };
    return .{ .day = try dayFrom(sent.day), .rows = rows, .assets = sideFrom(sent.assets), .liabilities = sideFrom(sent.liabilities) };
}

fn sideFrom(sent: ?Side) records.Side {
    const side = sent orelse return .{};
    return .{ .total = .of(side.total), .count = side.count, .inactive = side.inactive };
}

pub fn projectsFrom(scratch: Allocator, sent: Projects) FromError!records.Projects {
    const stores = @import("domain/projects/store.zig");
    const groups = try scratch.alloc(records.ProjectGroup, sent.groups.len);
    for (groups, sent.groups) |*slot, group| {
        const cards = try scratch.alloc(records.ProjectCard, group.projects.len);
        for (cards, group.projects) |*card, each| card.* = .{ .id = each.id, .name = each.name, .progress = each.progress };
        slot.* = .{ .id = group.id, .name = group.name, .projects = cards };
    }
    const archived = try scratch.alloc(records.ArchivedProject, sent.archived.len);
    for (archived, sent.archived) |*slot, each| {
        slot.* = .{ .id = each.id, .name = each.name, .group = each.group, .on = try dayFrom(each.on) };
    }
    const choices = try scratch.alloc(stores.Group, sent.choices.len);
    for (choices, sent.choices) |*slot, choice| slot.* = .{ .id = choice.id, .name = choice.name };
    return .{ .groups = groups, .archived = archived, .all_groups = choices };
}

pub fn projectFrom(scratch: Allocator, sent: Project) FromError!records.Project {
    const spends = try scratch.alloc(records.Spend, sent.spends.len);
    for (spends, sent.spends) |*slot, each| slot.* = .{
        .name = each.name,
        .color = each.color,
        .expected = .of(each.expected),
        .used = .of(each.used),
        .progress = each.progress,
    };
    const items = try scratch.alloc(records.Item, sent.items.len);
    for (items, sent.items) |*slot, each| slot.* = .{
        .id = each.id,
        .account = each.account,
        .description = each.description,
        .category = each.category,
        .color = each.color,
        .expected = .of(each.expected),
        .used = .of(each.used),
        .entries = each.entries,
    };
    return .{
        .id = sent.id,
        .name = sent.name,
        .group = sent.group,
        .group_name = sent.group_name,
        .archived = if (sent.archived) |on| try dayFrom(on) else null,
        .expected = .of(sent.expected),
        .used = .of(sent.used),
        .progress = sent.progress,
        .touched = sent.touched,
        .transactions = sent.transactions,
        .spends = spends,
        .items = items,
    };
}

/// What stops a screen on the way in: one not of the sizes it has, or no memory.
pub const FromError = Allocator.Error || error{Invalid};

fn narrow(comptime T: type, value: u32) error{Invalid}!T {
    return std.math.cast(T, value) orelse error.Invalid;
}

fn dayFrom(value: i32) error{Invalid}!date.Date {
    const ledger_wire = @import("infrastructure/http/wire/ledger_wire.zig");
    return ledger_wire.day(value) catch error.Invalid;
}

fn monthFrom(year: u32, month: u32) error{Invalid}!date.YearMonth {
    if (month < 1 or month > 12) return error.Invalid;
    return .{ .year = try narrow(u16, year), .month = @intCast(month) };
}

fn givenMonth(sent: Month) error{Invalid}!date.YearMonth {
    return monthFrom(sent.year, sent.month);
}
