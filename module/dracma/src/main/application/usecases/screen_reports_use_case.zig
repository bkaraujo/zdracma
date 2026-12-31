//! What the screens of the desktop ask (Início, Evolução, Patrimônio, Orçamento and the values behind them, Extrato,
//! the drawer of an entry, Parcelamentos, Plano de contas and Projetos), and its answer: in one place, so that the
//! standalone mode computes on its ledger what the server computes for the client, whose screens only draw it. Each
//! report is that of the use case of its screen; the results live in `scratch` and borrow from the ledger: valid until
//! it changes.
const std = @import("std");
const Allocator = std.mem.Allocator;

const drawers = @import("application/usecases/drawer_use_case.zig");
const entries = @import("application/usecases/entries_use_case.zig");
const overview = @import("application/usecases/overview_use_case.zig");
const planning = @import("application/usecases/planning_use_case.zig");
const records = @import("application/usecases/records_use_case.zig");
const worth = @import("application/usecases/worth_use_case.zig");
const Ledger = @import("domain/ledger/ledger.zig").Ledger;
const statements = @import("domain/ledger/statement.zig");
const Id = @import("domain/shared.zig").id.Id;
const date = @import("domain/shared.zig").date;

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

/// The report asked of `ledger`, computed here.
pub fn answer(ledger: *const Ledger, scratch: Allocator, request: Request) Allocator.Error!Report {
    const overviewed: overview.OverviewUseCase = .{ .ledger = ledger };
    const worthy: worth.WorthUseCase = .{ .ledger = ledger };
    const planned: planning.PlanningUseCase = .{ .ledger = ledger };
    const entered: entries.EntriesUseCase = .{ .ledger = ledger };
    const recorded: records.RecordsUseCase = .{ .ledger = ledger };
    return switch (request) {
        .home => |asked| .{ .home = try overviewed.home(scratch, asked.today, asked.span) },
        .evolution => |asked| .{ .evolution = try overviewed.evolution(scratch, .{
            .year = asked.year,
            .today = asked.today,
            .planned = asked.planned,
            .all = true,
        }) },
        .value => |asked| .{ .value = try overviewed.detail(scratch, .{
            .year = asked.year,
            .account = asked.account,
            .column = asked.column,
            .planned = asked.planned,
            .all = true,
        }, asked.today) },
        .net_worth => |asked| .{ .net_worth = try worthy.netWorth(scratch, asked.year, asked.today, "") },
        .memory => |asked| .{ .memory = try worthy.memory(scratch, .{
            .year = asked.year,
            .account = asked.account,
            .column = asked.column,
            .plain = true,
        }) },
        .budget => |asked| .{ .budget = try planned.budget(scratch, asked.year, "") },
        .statement => |asked| .{ .statement = try entered.statement(scratch, .{
            .month = asked.month,
            .show = asked.show,
            .checked = asked.checked,
        }) },
        .installments => |month| .{ .installments = try entered.installments(scratch, month, "") },
        .chart => |day| .{ .chart = try recorded.chart(scratch, day, "") },
        .projects => .{ .projects = try recorded.projects(scratch, "") },
        .project => |id| .{ .project = try recorded.project(scratch, id) },
        .entry => |id| .{ .entry = try drawers.sheet(scratch, ledger, id) },
    };
}
