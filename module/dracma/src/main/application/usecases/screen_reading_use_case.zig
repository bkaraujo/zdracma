//! The report of a screen of the desktop, computed on what it reads of the ledger where it is kept, as the routes of the
//! server do: each screen reads its part (the totals by month and only the transactions it lists), never the ledger
//! whole. What each one reads is said by the use case of the screen, the same for the server.
const std = @import("std");
const Allocator = std.mem.Allocator;

const LedgerParts = @import("application/ports/ledger_parts.zig").LedgerParts;
const Part = @import("application/ports/shared_ledger.zig").Part;
const reports = @import("application/usecases/screen_reports_use_case.zig");
const Id = @import("domain/shared/id.zig").Id;

/// Reads through the port and computes; it owns nothing.
pub const ScreenReadingUseCase = struct {
    parts: LedgerParts,

    /// The report asked of `ledger`. `scratch` is an arena: what was read stays in it, and the report borrows from that.
    pub fn read(self: ScreenReadingUseCase, scratch: Allocator, ledger: Id, request: reports.Request) !reports.Report {
        const found = try scratch.create(@import("domain/replication/replica.zig").Replica);
        found.* = try self.parts.read(scratch, ledger, partOf(request));
        return reports.answer(&found.ledger, scratch, request);
    }
};

/// What the screen that asks `request` reads of the ledger.
pub fn partOf(request: reports.Request) Part {
    const drawers = @import("application/usecases/drawer_use_case.zig");
    const entries = @import("application/usecases/entries_use_case.zig");
    const overview = @import("application/usecases/overview_use_case.zig");
    const planning = @import("application/usecases/planning_use_case.zig");
    const records = @import("application/usecases/records_use_case.zig");
    return switch (request) {
        .home => |asked| overview.homePart(asked.today, asked.span),
        .evolution => |asked| overview.yearPart(asked.year, null),
        .value => |asked| overview.yearPart(asked.year, asked.account),
        .net_worth => |asked| overview.yearPart(asked.year, null),
        .memory => |asked| overview.yearPart(asked.year, asked.account),
        .budget => |asked| planning.budgetPart(asked.year),
        .statement => |asked| entries.statementPart(asked.month),
        .installments => |month| entries.installmentsPart(month),
        .chart => |day| records.chartPart(day),
        .projects => records.projectsPart(null),
        .project => |id| records.projectsPart(id),
        .entry => |id| drawers.part(id),
    };
}
