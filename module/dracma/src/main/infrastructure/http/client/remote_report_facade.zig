//! The reports of the screens in the client mode: each is asked of the routes of the screens of the ledger on the server
//! (`infrastructure/http/server/screen_routes.zig`), which computes it, so that the client only draws it. A session that
//! ended on the server is `expired`; a server that cannot be reached is refused as `server.unreachable`, anything else
//! that fails as `server.failed`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const facades = @import("application/ports/report_facade.zig");
const reports = @import("application/usecases/screen_reports_use_case.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const remotes = @import("infrastructure/http/client/remote.zig");

const module_name: []const u8 = "dracma.infrastructure.http.client";

/// The path of a request under its ledger.
const Path = struct {
    arena: Allocator,
    ledger: Id,

    fn of(self: Path, comptime rest: []const u8, args: anytype) Allocator.Error![]const u8 {
        var text: [36]u8 = undefined;
        return std.fmt.allocPrint(self.arena, "/api/v1/ledgers/{s}" ++ rest, .{ids.text(self.ledger, &text)} ++ args);
    }
};

pub const RemoteReportFacade = struct {
    remote: *remotes.Remote,

    /// Valid while `self` is.
    pub fn facade(self: *RemoteReportFacade) facades.ReportFacade {
        return .{ .context = self, .read_fn = read };
    }

    fn read(context: *anyopaque, scratch: Allocator, ledger: Id, request: reports.Request) facades.Answer {
        const self: *RemoteReportFacade = @ptrCast(@alignCast(context));
        return self.asked(scratch, .{ .arena = scratch, .ledger = ledger }, request) catch |err| switch (err) {
            error.Unreachable => .{ .refused = remotes.unreachable_refusal },
            else => blk: {
                const logger = @import("commons/logger.zig");
                logger.warn(module_name, "report not read: {t}", .{err});
                break :blk .{ .refused = remotes.failed_refusal };
            },
        };
    }

    fn asked(self: *RemoteReportFacade, scratch: Allocator, path: Path, request: reports.Request) !facades.Answer {
        const date = @import("domain/shared/date.zig");
        switch (request) {
            .home => |of| {
                const where = try path.of("/home?span={d}&day={d}", .{ of.span, date.serial(of.today) });
                return self.get(.home, scratch, where);
            },
            .evolution => |of| {
                const found = .{ of.year, date.serial(of.today), of.planned };
                const where = try path.of("/evolution?year={d}&day={d}&all=true&planned={}", found);
                return self.get(.evolution, scratch, where);
            },
            .value => |of| {
                var text: [36]u8 = undefined;
                // The result has no account.
                const account = if (of.account) |id| try std.fmt.allocPrint(scratch, "&account={s}", .{ids.text(id, &text)}) else "";
                const where = try path.of("/evolution/detail?year={d}&day={d}&all=true&column={d}&planned={}{s}", .{
                    of.year, date.serial(of.today), of.column, of.planned, account,
                });
                return self.get(.value, scratch, where);
            },
            .net_worth => |of| {
                const where = try path.of("/net-worth?year={d}&day={d}", .{ of.year, date.serial(of.today) });
                return self.get(.net_worth, scratch, where);
            },
            .memory => |of| {
                var text: [36]u8 = undefined;
                const where = try path.of("/net-worth/memory?year={d}&day={d}&plain=true&account={s}&column={d}", .{
                    of.year, date.serial(of.today), ids.text(of.account, &text), of.column,
                });
                return self.get(.memory, scratch, where);
            },
            .budget => |of| {
                const where = try path.of("/budget?year={d}&day={d}", .{ of.year, date.serial(of.today) });
                return self.get(.budget, scratch, where);
            },
        }
    }

    /// Asks `path` and makes of what it sends the report `tag`.
    fn get(self: *RemoteReportFacade, comptime tag: Tag, scratch: Allocator, path: []const u8) !facades.Answer {
        return switch (try self.remote.call(Read(tag).Sent, scratch, .get, path, null)) {
            .done => |sent| .{ .report = @unionInit(reports.Report, @tagName(tag), try Read(tag).from(scratch, sent)) },
            .refused => |refused| if (refused.status.code() == 401) .expired else .{ .refused = refused.refusal },
        };
    }
};

const Tag = std.meta.Tag(reports.Report);

/// What the route of each report sends, and how the report is made of it.
fn Read(comptime tag: Tag) type {
    const report_wire = @import("infrastructure/http/wire/report_wire.zig");
    const screen_wire = @import("infrastructure/http/wire/screen_wire.zig");
    return switch (tag) {
        .home => struct {
            const Sent = report_wire.Home;
            const from = report_wire.homeFrom;
        },
        .evolution => struct {
            const Sent = report_wire.Evolution;
            const from = report_wire.evolutionFrom;
        },
        .value => struct {
            const Sent = report_wire.EvolutionDetail;
            const from = report_wire.detailFrom;
        },
        .net_worth => struct {
            const Sent = report_wire.NetWorth;
            const from = report_wire.netWorthFrom;
        },
        .memory => struct {
            const Sent = report_wire.Memory;
            const from = report_wire.memoryFrom;
        },
        .budget => struct {
            const Sent = screen_wire.Budget;
            const from = screen_wire.budgetFrom;
        },
    };
}
