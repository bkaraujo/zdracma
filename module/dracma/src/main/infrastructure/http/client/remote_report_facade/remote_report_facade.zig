//! The functions of `client/remote_report_facade`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const facades = @import("application/screens.zig");
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const remotes = @import("infrastructure/http/client/remote.zig");
const types = @import("infrastructure/http/client/remote_report_facade/types.zig");
const Path = types.Path;
const RemoteReportFacade = types.RemoteReportFacade;
const Tag = types.Tag;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.http.client.remote_report_facade";

/// Valid while `self` is.
pub fn facade(self: *RemoteReportFacade) facades.ReportFacade {
    return .{ .context = self, .read_fn = read };
}

fn read(context: *anyopaque, scratch: Allocator, ledger: Id, wanted: facades.Asked) facades.Answer {
    const self: *RemoteReportFacade = @ptrCast(@alignCast(context));
    return self.asked(scratch, .{ .arena = scratch, .ledger = ledger, .again = wanted.again }, wanted.request) catch |err| switch (err) {
        error.Unreachable => .{ .refused = remotes.unreachable_refusal },
        else => blk: {
            const logger = @import("commons/logger.zig");
            logger.warn(module_name, "report not read: {t}", .{err});
            break :blk .{ .refused = remotes.failed_refusal };
        },
    };
}

pub fn asked(self: *RemoteReportFacade, scratch: Allocator, path: Path, request: facades.Request) !facades.Answer {
    const date = @import("commons/time.zig").date;

    const paths = @import("infrastructure/http/client/remote_report_facade/path.zig");
    switch (request) {
        .home => |of| {
            const where = try paths.of(path, "/home?span={d}&day={d}", .{ of.span, date.serial(of.today) });
            return get(self, .home, path, where);
        },
        .evolution => |of| {
            const found = .{ of.year, date.serial(of.today), of.planned };
            const where = try paths.of(path, "/evolution?year={d}&day={d}&all=true&planned={}", found);
            return get(self, .evolution, path, where);
        },
        .value => |of| {
            var text: [36]u8 = undefined;
            // The result has no account.
            const account = if (of.account) |id| try std.fmt.allocPrint(scratch, "&account={s}", .{ids.text(id, &text)}) else "";
            const where = try paths.of(path, "/evolution/detail?year={d}&day={d}&all=true&column={d}&planned={}{s}", .{
                of.year, date.serial(of.today), of.column, of.planned, account,
            });
            return get(self, .value, path, where);
        },
        .net_worth => |of| {
            const where = try paths.of(path, "/net-worth?year={d}&day={d}", .{ of.year, date.serial(of.today) });
            return get(self, .net_worth, path, where);
        },
        .memory => |of| {
            var text: [36]u8 = undefined;
            const where = try paths.of(path, "/net-worth/memory?year={d}&day={d}&plain=true&account={s}&column={d}", .{
                of.year, date.serial(of.today), ids.text(of.account, &text), of.column,
            });
            return get(self, .memory, path, where);
        },
        .budget => |of| {
            const where = try paths.of(path, "/budget?year={d}&day={d}", .{ of.year, date.serial(of.today) });
            return get(self, .budget, path, where);
        },
        .statement => |of| {
            const found = .{ of.month.year, of.month.month, @tagName(of.show) };
            var where = try paths.of(path, "/statement?year={d}&month={d}&show={s}", found);
            if (of.checked) |checked| {
                var list: std.ArrayList(u8) = .empty;
                for (checked) |id| {
                    var text: [36]u8 = undefined;
                    if (list.items.len > 0) try list.append(scratch, ',');
                    try list.appendSlice(scratch, ids.text(id, &text));
                }
                where = try std.fmt.allocPrint(scratch, "{s}&accounts={s}", .{ where, list.items });
            }
            return get(self, .statement, path, where);
        },
        .installments => |month| {
            const where = try paths.of(path, "/installments?year={d}&month={d}", .{ month.year, month.month });
            return get(self, .installments, path, where);
        },
        .chart => |day| return get(self, .chart, path, try paths.of(path, "/chart?day={d}", .{date.serial(day)})),
        .projects => return get(self, .projects, path, try paths.of(path, "/projects", .{})),
        .project => |id| {
            var text: [36]u8 = undefined;
            return get(self, .project, path, try paths.of(path, "/projects/{s}", .{ids.text(id, &text)}));
        },
        .entry => |id| {
            var text: [36]u8 = undefined;
            return get(self, .entry, path, try paths.of(path, "/transactions/{s}", .{ids.text(id, &text)}));
        },
    }
}

/// The report `tag`, made of what the last change brought of `where` (under the ledger), or else of what the server
/// answers there.
fn get(self: *RemoteReportFacade, comptime tag: Tag, path: Path, where: []const u8) !facades.Answer {
    const scratch = path.arena;
    if (self.views) |views| {
        if (try views.take(scratch, tag, .{ .ledger = path.ledger, .path = where, .again = path.again })) |body| {
            const protobuf = @import("commons/protobuf.zig");
            return made(tag, scratch, try protobuf.decode(Read(tag).Sent, scratch, body, .{}));
        }
    }
    const whole = try std.mem.concat(scratch, u8, &.{ try remotes.route(scratch, "/ledgers/{s}", path.ledger), where });
    return switch (try self.remote.call(Read(tag).Sent, scratch, .get, whole, null)) {
        .done => |sent| made(tag, scratch, sent),
        .refused => |refused| switch (refused.status.code()) {
            401 => .expired,
            // A project or an entry that is no longer there.
            404 => switch (tag) {
                .project, .entry => .{ .report = @unionInit(facades.Report, @tagName(tag), null) },
                else => .{ .refused = refused.refusal },
            },
            else => .{ .refused = refused.refusal },
        },
    };
}

fn made(comptime tag: Tag, scratch: Allocator, sent: Read(tag).Sent) !facades.Answer {
    return .{ .report = @unionInit(facades.Report, @tagName(tag), try Read(tag).from(scratch, sent)) };
}

/// What the route of each report sends, and how the report is made of it.
fn Read(comptime tag: Tag) type {
    const report_wire = @import("infrastructure/http/wire.zig").report;
    const screen_wire = @import("infrastructure/http/wire.zig").screen;
    const entry_wire = @import("infrastructure/http/wire.zig").entry;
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
        .statement => struct {
            const Sent = screen_wire.Statement;
            const from = screen_wire.statementFrom;
        },
        .installments => struct {
            const Sent = screen_wire.Installments;
            const from = screen_wire.installmentsFrom;
        },
        .chart => struct {
            const Sent = screen_wire.Chart;
            const from = screen_wire.chartFrom;
        },
        .projects => struct {
            const Sent = screen_wire.Projects;
            const from = screen_wire.projectsFrom;
        },
        .project => struct {
            const Sent = screen_wire.Project;
            const from = screen_wire.projectFrom;
        },
        .entry => struct {
            const Sent = entry_wire.Entry;
            const from = entry_wire.sheetFrom;
        },
    };
}
