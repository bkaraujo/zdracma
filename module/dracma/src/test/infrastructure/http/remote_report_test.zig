//! The reports of the client mode over the routes of the server (`api.zig`): each one as computed here on the ledger
//! the server keeps, a server down, failing or sending what is not a report, and a session that ended.
const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const memory = @import("../../application/memory_access.zig");
const apis = @import("api.zig");
const facades = @import("application/ports/report_facade.zig");
const reports = @import("application/usecases/screen_reports_use_case.zig");
const calls = @import("commons/protocol/http/call.zig");
const Id = @import("domain/shared/id.zig").Id;
const remotes = @import("infrastructure/http/client/remote.zig");
const RemoteAccessFacade = @import("infrastructure/http/client/remote_access_facade.zig").RemoteAccessFacade;
const RemoteReportFacade = @import("infrastructure/http/client/remote_report_facade.zig").RemoteReportFacade;
const fixture = @import("screens_fixture.zig");

const Loop = struct {
    api: *apis.Api,
    down: bool = false,
    canned: ?calls.Reply = null,

    fn transport(self: *Loop) remotes.Transport {
        return .{ .context = self, .send_fn = send };
    }

    fn send(context: *anyopaque, arena: std.mem.Allocator, call: calls.Call) remotes.Error!calls.Reply {
        const self: *Loop = @ptrCast(@alignCast(context));
        if (self.down) return error.Unreachable;
        if (self.canned) |reply| return reply;
        var token: ?[]const u8 = null;
        for (call.headers) |field| {
            if (std.mem.eql(u8, field.name, "authorization")) token = field.value["Bearer ".len..];
        }
        const response = self.api.callIn(arena, call.method, call.path, token, call.body) catch return error.Failed;
        return .{ .status = response.status, .body = response.body.bytes };
    }
};

const Setup = struct {
    api: apis.Api,
    loop: Loop,
    remote: remotes.Remote,
    access: RemoteAccessFacade,
    reports: RemoteReportFacade,

    /// Casa with what the fixture writes, and Bruno signed in.
    fn init(self: *Setup) !void {
        try self.api.init();
        self.loop = .{ .api = &self.api };
        self.remote = .{ .gpa = gpa, .transport = self.loop.transport() };
        self.access = .{ .remote = &self.remote };
        self.reports = .{ .remote = &self.remote };

        const sessions = @import("infrastructure/http/server/sessions.zig");
        const opened = try self.api.open.open(.of(memory.bruno, .{ .login = "x", .name = "X" }, sessions.nowMs(self.api.open.io)));
        try fixture.seed(&self.api, try self.api.allocator().dupe(u8, &opened));
        try self.remote.keep(&opened);
    }

    fn deinit(self: *Setup) void {
        self.access.deinit();
        self.remote.deinit();
        self.api.deinit();
    }

    fn read(self: *Setup, request: reports.Request) facades.Answer {
        return self.reports.facade().read(self.api.allocator(), memory.casa, request);
    }

    /// What the server answers is what is computed here on the ledger it keeps.
    fn same(self: *Setup, request: reports.Request) !void {
        const ledger = &self.api.memory.kept.?.ledger;
        const here = try reports.answer(ledger, self.api.allocator(), request);
        try std.testing.expectEqualDeep(here, self.read(request).report);
    }

    fn can(self: *Setup, value: anytype) !void {
        self.loop.canned = .{ .status = .ok, .body = try apis.encode(self.api.allocator(), value) };
    }

    fn failed(self: *Setup, request: reports.Request) !void {
        try equalText("server.failed", self.read(request).refused.key);
    }
};

const today: @import("domain/shared/date.zig").Date = .{ .year = 2026, .month = 12, .day = 21 };

fn yearly() reports.Yearly {
    return .{ .year = 2026, .today = today };
}

fn counted() reports.Planned {
    return .{ .year = 2026, .today = today, .planned = false };
}

fn valueOf(account: Id, column: u8) reports.Request {
    return .{ .value = .{ .year = 2026, .today = today, .account = account, .column = column, .planned = false } };
}

fn memoryOf(account: Id, column: u8) reports.Request {
    return .{ .memory = .{ .year = 2026, .today = today, .account = account, .column = column } };
}

test "each report of the client mode is the one computed here on the ledger of the server" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    for ([_]u16{ 1, 3, 6, 12 }) |span| try setup.same(.{ .home = .{ .today = today, .span = span } });
    try setup.same(.{ .evolution = counted() });
    try setup.same(.{ .evolution = .{ .year = 2026, .today = today, .planned = true } });
    // The result: no account.
    try setup.same(.{ .value = .{ .year = 2026, .today = today, .account = null, .column = 12, .planned = true } });
    try setup.same(.{ .net_worth = yearly() });
    try setup.same(.{ .budget = yearly() });
    for ([_]Id{ fixture.expense, fixture.moradia, fixture.aluguel, fixture.mercado, fixture.salario }) |account| {
        for ([_]u8{ 10, 11, 12, 13 }) |column| try setup.same(valueOf(account, column));
    }
    for ([_]Id{ fixture.asset, fixture.nubank, fixture.liability, fixture.btg }) |account| {
        for ([_]u8{ 0, 10, 11, 12 }) |column| try setup.same(memoryOf(account, column));
    }
}

test "a server down or failing is refused as the client says it; a session ended is told apart" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const home: reports.Request = .{ .home = .{ .today = today, .span = 6 } };
    setup.loop.down = true;
    try equalText("server.unreachable", setup.read(home).refused.key);
    setup.loop.down = false;
    try equalText("screen.span.invalid", setup.read(.{ .home = .{ .today = today, .span = 5 } }).refused.key);
    setup.loop.canned = .{ .status = .ok, .body = "\xff\xff\xff" };
    try setup.failed(home);
    setup.loop.canned = null;
    setup.remote.forget();
    try expect(setup.read(home) == .expired);
}

test "what the server sends that is not of the sizes of a report is refused" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const home: reports.Request = .{ .home = .{ .today = today, .span = 6 } };

    const report_wire = @import("infrastructure/http/wire/report_wire.zig");
    try setup.can(report_wire.Home{ .months = &.{.{ .year = 2026, .month = 13 }} });
    try setup.failed(home);
    try setup.can(report_wire.Home{ .months = &.{.{ .year = 2026, .month = 0 }} });
    try setup.failed(home);
    try setup.can(report_wire.Home{ .months = &.{.{ .year = 70_000, .month = 1 }} });
    try setup.failed(home);

    const evolution: reports.Request = .{ .evolution = counted() };
    const cells: [14]report_wire.EvolutionCell = @splat(.{});
    try setup.can(report_wire.Evolution{ .year = 2026, .rows = &.{.{ .name = "a", .cells = cells[0..3] }} });
    try setup.failed(evolution);
    try setup.can(report_wire.Evolution{ .year = 2026, .rows = &.{.{ .name = "a", .cells = &cells, .depth = 300 }} });
    try setup.failed(evolution);
    try setup.can(report_wire.Evolution{ .year = 70_000 });
    try setup.failed(evolution);

    const worth: reports.Request = .{ .net_worth = yearly() };
    const months: [12]i64 = @splat(0);
    try setup.can(report_wire.NetWorth{ .year = 2026, .last = 12, .worth = &months });
    try setup.failed(worth);
    try setup.can(report_wire.NetWorth{ .year = 2026, .worth = months[0..2] });
    try setup.failed(worth);
    try setup.can(report_wire.NetWorth{ .year = 70_000, .worth = &months });
    try setup.failed(worth);
    try setup.can(report_wire.NetWorth{ .year = 2026, .worth = &months, .rows = &.{.{ .balances = months[0..2] }} });
    try setup.failed(worth);
    try setup.can(report_wire.NetWorth{ .year = 2026, .worth = &months, .rows = &.{.{ .balances = &months, .depth = 300 }} });
    try setup.failed(worth);

    const budget: reports.Request = .{ .budget = yearly() };

    const screen_wire = @import("infrastructure/http/wire/screen_wire.zig");
    try setup.can(screen_wire.Budget{ .year = 2026, .result = months[0..2] });
    try setup.failed(budget);
    try setup.can(screen_wire.Budget{ .year = 70_000, .result = &months });
    try setup.failed(budget);
    try setup.can(screen_wire.Budget{ .year = 2026, .result = &months, .rows = &.{.{ .months = months[0..2] }} });
    try setup.failed(budget);
    try setup.can(screen_wire.Budget{ .year = 2026, .result = &months, .rows = &.{.{ .months = &months, .depth = 300 }} });
    try setup.failed(budget);
}
