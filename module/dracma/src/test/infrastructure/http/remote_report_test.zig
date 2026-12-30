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
const statements = @import("domain/ledger/statement.zig");
const Id = @import("domain/shared/id.zig").Id;
const remotes = @import("infrastructure/http/client/remote.zig");
const RemoteAccessFacade = @import("infrastructure/http/client/remote_access_facade.zig").RemoteAccessFacade;
const RemoteReportFacade = @import("infrastructure/http/client/remote_report_facade.zig").RemoteReportFacade;
const fixture = @import("screens_fixture.zig");

const Loop = struct {
    api: *apis.Api,
    down: bool = false,
    canned: ?calls.Reply = null,
    /// How many calls reached the server.
    calls: u32 = 0,

    fn transport(self: *Loop) remotes.Transport {
        return .{ .context = self, .send_fn = send };
    }

    fn send(context: *anyopaque, arena: std.mem.Allocator, call: calls.Call) remotes.Error!calls.Reply {
        const self: *Loop = @ptrCast(@alignCast(context));
        if (self.down) return error.Unreachable;
        self.calls += 1;
        if (self.canned) |reply| return reply;
        var token: ?[]const u8 = null;
        for (call.headers) |field| {
            if (std.mem.eql(u8, field.name, "authorization")) token = field.value["Bearer ".len..];
            if (std.mem.eql(u8, field.name, @import("infrastructure/http/wire/view_wire.zig").field)) self.api.views = field.value;
        }
        defer self.api.views = "";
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
        return self.reports.facade().read(self.api.allocator(), memory.casa, .{ .request = request });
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

/// The transaction of the ledger the server keeps that shows as `name`.
fn written(setup: *Setup, name: []const u8) Id {
    for (setup.api.memory.kept.?.ledger.transactions.all()) |transaction| {
        if (std.mem.eql(u8, transaction.shown(), name)) return transaction.id;
    }
    unreachable;
}

fn extract(show: statements.Show, checked: ?[]const Id) reports.Request {
    return .{ .statement = .{ .month = .{ .year = 2026, .month = 12 }, .show = show, .checked = checked } };
}

test "Extrato, Parcelamentos, Plano de contas, Projetos and the drawer of the client mode are those computed on the server" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    for ([_]statements.Show{ .both, .realized, .planned }) |show| try setup.same(extract(show, null));
    try setup.same(extract(.both, &.{}));
    try setup.same(extract(.both, &.{ fixture.nubank, fixture.btg }));
    for ([_]u8{ 1, 12 }) |month| try setup.same(.{ .installments = .{ .year = 2026, .month = month } });
    try setup.same(.{ .installments = .{ .year = 2030, .month = 1 } });
    try setup.same(.{ .chart = today });
    try setup.same(.projects);
    for ([_]Id{ fixture.cozinha, fixture.viagem, fixture.mudanca }) |project| try setup.same(.{ .project = project });
    for ([_][]const u8{ "Café", "Feira do mês", "Notebook", "Tinta" }) |name| try setup.same(.{ .entry = written(&setup, name) });

    // Reversed, the entry has a reversal to show.
    const entry_wire = @import("infrastructure/http/wire/entry_wire.zig");
    const rent = written(&setup, "Aluguel");
    var text: [36]u8 = undefined;
    const ids = @import("domain/shared/id.zig");
    const route = try std.fmt.allocPrint(setup.api.allocator(), "{s}/{s}/reversals", .{
        try setup.api.route("/ledgers/{s}/transactions", memory.casa), ids.text(rent, &text),
    });
    const reversal: entry_wire.EntryReversal = .{ .version = setup.api.memory.version, .day = fixture.day(2026, 12, 21) };
    const answered = try setup.api.call(.post, route, setup.remote.token.items, try setup.api.encoded(reversal));
    try equal(.ok, answered.status);
    try setup.same(.{ .entry = rent });

    // What is not there is none.
    try expect(setup.read(.{ .entry = @splat(99) }).report.entry == null);
    try expect(setup.read(.{ .project = @splat(99) }).report.project == null);
    const ledger = &setup.api.memory.kept.?.ledger;
    try expect((try reports.answer(ledger, setup.api.allocator(), .{ .entry = @splat(99) })).entry == null);
}

test "a report on the screen takes what the change made here brought, without asking the server" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const a = setup.api.allocator();
    var views: @import("infrastructure/http/client/screen_views.zig").ScreenViews = .{ .gpa = gpa };
    defer views.deinit();
    var store: @import("infrastructure/http/client/remote_ledger_store.zig").RemoteLedgerStore = .{ .remote = &setup.remote, .views = &views };
    defer store.deinit();
    setup.reports.views = &views;
    const facade = setup.reports.facade();
    const wanted = [_]reports.Request{ .{ .evolution = counted() }, valueOf(fixture.mercado, 11), .{ .entry = fixture.imported } };
    for (wanted) |request| _ = facade.read(a, memory.casa, .{ .request = request }).report;

    var replica = try store.store().load(gpa, memory.casa);
    defer replica.deinit();
    const before = setup.loop.calls;
    const group: @import("domain/replication/event.zig").Payload = .{ .group_saved = .{ .id = @splat(60), .name = "Obras" } };
    try store.store().persist(a, &replica, &.{group});
    try equalText("", setup.remote.views);
    const ledger = &setup.api.memory.kept.?.ledger;
    for (wanted) |request| {
        const here = try reports.answer(ledger, a, request);
        try std.testing.expectEqualDeep(here, facade.read(a, memory.casa, .{ .request = request, .again = true }).report);
    }
    try equal(before + 1, setup.loop.calls);
    // Taken, the next reading asks again.
    _ = facade.read(a, memory.casa, .{ .request = wanted[0], .again = true }).report;
    try equal(before + 2, setup.loop.calls);

    // Kept, but with no memory here for what it brought: asked for too.
    views.gpa = std.testing.failing_allocator;
    try store.store().persist(a, &replica, &.{group});
    views.gpa = gpa;
    _ = facade.read(a, memory.casa, .{ .request = wanted[0], .again = true }).report;
    try equal(before + 4, setup.loop.calls);
}

test "what the server sends of a screen that is not of its sizes is refused" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const screen_wire = @import("infrastructure/http/wire/screen_wire.zig");
    const entry_wire = @import("infrastructure/http/wire/entry_wire.zig");
    const far = std.math.maxInt(i32);

    const statement = extract(.both, null);
    try setup.can(screen_wire.Statement{ .lines = &.{.{ .day = far }} });
    try setup.failed(statement);
    try setup.can(screen_wire.Statement{ .lines = &.{.{ .number = 70_000 }} });
    try setup.failed(statement);

    const installments: reports.Request = .{ .installments = .{ .year = 2026, .month = 12 } };
    const months: [9]screen_wire.MonthTotal = @splat(.{ .year = 2026, .month = 1 });
    var wrong = months;
    wrong[0].month = 13;
    try setup.can(screen_wire.Installments{ .months = months[0..2] });
    try setup.failed(installments);
    try setup.can(screen_wire.Installments{ .months = &wrong });
    try setup.failed(installments);
    const month: screen_wire.Month = .{ .year = 2026, .month = 1 };
    try setup.can(screen_wire.Installments{ .months = &months, .purchases = &.{.{ .last = month }} });
    try setup.failed(installments);
    try setup.can(screen_wire.Installments{ .months = &months, .purchases = &.{.{ .first = month }} });
    try setup.failed(installments);

    try setup.can(screen_wire.Chart{ .rows = &.{.{ .depth = 300 }} });
    try setup.failed(.{ .chart = today });
    try setup.can(screen_wire.Projects{ .archived = &.{.{ .on = far }} });
    try setup.failed(.projects);
    try setup.can(screen_wire.Project{ .archived = far });
    try setup.failed(.{ .project = fixture.cozinha });

    // What the server leaves out is none: no sums, no sides.
    try setup.can(screen_wire.Installments{ .months = &months });
    try equal(0, setup.read(installments).report.installments.sums.value.cents);
    try setup.can(screen_wire.Chart{});
    try equal(0, setup.read(.{ .chart = today }).report.chart.assets.count);

    const entry: reports.Request = .{ .entry = fixture.imported };
    try setup.can(entry_wire.Entry{ .lines = &.{.{ .memo = "nota" }} });
    try equalText("nota", setup.read(entry).report.entry.?.lines[0].memo.?);
    try setup.can(entry_wire.Entry{ .day = far });
    try setup.failed(entry);
    try setup.can(entry_wire.Entry{ .years = &.{.{ .year = 70_000 }} });
    try setup.failed(entry);
    try setup.can(entry_wire.Entry{ .installments = 70_000 });
    try setup.failed(entry);
    try setup.can(entry_wire.Entry{ .lines = &.{.{ .installment = 70_000 }} });
    try setup.failed(entry);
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

    const far = std.math.maxInt(i32);
    try setup.can(report_wire.EvolutionDetail{ .entries = &.{.{ .day = far }} });
    try setup.failed(valueOf(fixture.mercado, 11));
    try setup.can(report_wire.Memory{ .entries = &.{.{ .day = -far }} });
    try setup.failed(memoryOf(fixture.nubank, 11));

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
