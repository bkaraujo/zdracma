//! What the screens of the reports of the desktop ask (Início, Evolução, Patrimônio, Orçamento and the values behind
//! them), and its answer: in one place, so that the standalone mode computes on its ledger what the server computes for
//! the client. Each report is that of the use case of its screen; the results live in `scratch` and borrow from the
//! ledger: valid until it changes.
const std = @import("std");
const Allocator = std.mem.Allocator;

const overview = @import("application/usecases/overview_use_case.zig");
const planning = @import("application/usecases/planning_use_case.zig");
const worth = @import("application/usecases/worth_use_case.zig");
const Ledger = @import("domain/ledger/ledger.zig").Ledger;
const date = @import("domain/shared/date.zig");
const Id = @import("domain/shared/id.zig").Id;

pub const Yearly = struct { year: u16, today: date.Date };

/// Evolução of a year, with the planned counted too or not.
pub const Planned = struct { year: u16, today: date.Date, planned: bool };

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
};

pub const Report = union(enum) {
    home: overview.Home,
    evolution: overview.Evolution,
    value: overview.Detail,
    net_worth: worth.NetWorth,
    memory: worth.Memory,
    budget: planning.Budget,
};

/// The report asked of `ledger`, computed here.
pub fn answer(ledger: *const Ledger, scratch: Allocator, request: Request) Allocator.Error!Report {
    const overviewed: overview.OverviewUseCase = .{ .ledger = ledger };
    const worthy: worth.WorthUseCase = .{ .ledger = ledger };
    const planned: planning.PlanningUseCase = .{ .ledger = ledger };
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
    };
}
