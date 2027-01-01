//! The functions of `screens/reports`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("application/screens/reports/types.zig");
const Report = types.Report;
const Request = types.Request;
const Ledger = @import("domain/ledger.zig").Ledger;

/// The report asked of `ledger`, computed here.
pub fn answer(ledger: *const Ledger, scratch: Allocator, request: Request) Allocator.Error!Report {
    const overview = @import("application/reporting.zig").overview;
    const overviewed: overview.OverviewUseCase = .{ .ledger = ledger };

    const worth = @import("application/reporting.zig").worth;
    const worthy: worth.WorthUseCase = .{ .ledger = ledger };

    const planning = @import("application/budget.zig").planning;
    const planned: planning.PlanningUseCase = .{ .ledger = ledger };

    const entries = @import("application/entries.zig");
    const entered: entries.EntriesUseCase = .{ .ledger = ledger };

    const records = @import("application/records.zig");
    const recorded: records.RecordsUseCase = .{ .ledger = ledger };

    const drawers = @import("application/entries.zig").drawer;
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
