//! The Plano de contas over the facade: the tree is the chart the facade keeps, and every write goes through it.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const memory = @import("../../application/memory_charts.zig");
const unused = @import("../../application/memory_transactions.zig").unused;
const fixture = @import("../../domain/fixture.zig");
const kind = @import("domain/ledger/kind.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const Id = @import("domain/shared/id.zig").Id;
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const facades = @import("infrastructure/ui/screens/facade/chart_facade.zig");
const locals = @import("infrastructure/ui/screens/facade/local/local_chart_facade.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;

const screen = desks.content.child("screen");
const rows = screen.child("tree").child("accounts").child("rows").child("rows");
const form = uis.Id.root.child("account").child("card");
const removal = uis.Id.root.child("removal").child("card");

/// A desk whose Plano de contas reads the fixture chart through a facade over memory.
const Over = struct {
    desk: Desk,
    ledger: ledgers.Ledger,
    charts: memory.MemoryCharts = .{},
    local: locals.LocalChartFacade,

    fn open(self: *Over) !void {
        try self.desk.init(true);
        self.ledger = try fixture.ledger(gpa);
        self.charts = .{};
        self.local = .{ .gpa = gpa, .use_case = .{ .ledger = &self.ledger, .charts = self.charts.repository(), .transactions = unused() } };
        self.desk.application.mirror = .{ .gpa = gpa, .facade = self.local.facade() };
        try self.desk.example(.chart);
        try self.desk.expand();
    }

    fn close(self: *Over) void {
        self.desk.deinit();
        self.ledger.deinit();
    }

    fn chart(self: *Over) *@import("infrastructure/ui/screens/chart.zig").Chart {
        return &self.desk.application.screens.chart;
    }
};

test "the tree is the chart of the facade, with no balances" {
    var over: Over = undefined;
    try over.open();
    defer over.close();
    try equal(@as(u32, 1), over.charts.loads);
    try expect(over.desk.rect(rows.at(1)).w > 0);
    try expect(over.desk.rect(screen.child("totals")).w == 0);
}

test "a new account, a change, a freeze and a delete go through the facade" {
    var over: Over = undefined;
    try over.open();
    defer over.close();
    const desk = &over.desk;

    try desk.click(rows.at(1).at(2).child("add"));
    try desk.click(form.child("name"));
    try desk.write("Poupança");
    try desk.click(form.child("actions").child("save"));
    try equal(@as(u32, 1), over.charts.saved);
    try expect(!over.chart().form.open);

    try desk.click(rows.at(2).at(2).child("edit"));
    try desk.click(form.child("name"));
    try desk.write("s");
    try desk.click(form.child("actions").child("save"));
    try equal(@as(u32, 2), over.charts.saved);

    try desk.click(rows.at(2).at(2).child("freeze"));
    try equal(@as(u32, 3), over.charts.saved);
    try equal(@as(usize, 0), over.chart().said.len);

    try desk.click(rows.at(2).at(2).child("delete"));
    try desk.click(removal.child("actions").child("delete"));
    try equal(@as(u32, 1), over.charts.removed);
    try expect(over.chart().removal.account == null);
}

test "what the rules refuse is shown, and an account that is in use stays" {
    var over: Over = undefined;
    try over.open();
    defer over.close();
    const desk = &over.desk;

    try desk.click(rows.at(1).at(2).child("add"));
    try desk.click(form.child("name"));
    try desk.write("X");
    try desk.click(form.child("actions").child("save"));
    try expect(over.chart().form.said.len > 0);
    try expect(over.chart().form.open);
    try desk.click(form.child("actions").child("cancel"));

    over.charts.used = 2;
    try desk.click(rows.at(2).at(2).child("delete"));
    try desk.click(removal.child("actions").child("delete"));
    try expect(over.chart().removal.said.len > 0);
    try equal(@as(u32, 0), over.charts.removed);
}

test "a storage that does not answer is shown, and asking again lists again" {
    var over: Over = undefined;
    try over.open();
    defer over.close();
    const desk = &over.desk;

    over.charts.fail = true;
    try desk.click(rows.at(2).at(2).child("freeze"));
    try expect(over.chart().said.len > 0);
    try desk.draw();
    try expect(over.desk.application.mirror.?.failure != null);
    try expect(over.desk.rect(screen.child("tree").child("failure")).w > 0);
    over.charts.fail = false;
    try desk.click(screen.child("tree").child("reload"));
    try desk.draw();
    try expect(over.desk.application.mirror.?.failure == null);
}

test "without a chart yet the screen says why, and has no dialogs" {
    var over: Over = undefined;
    try over.desk.init(true);
    defer over.desk.deinit();
    over.ledger = try fixture.ledger(gpa);
    defer over.ledger.deinit();
    over.charts = .{ .fail = true };
    over.local = .{ .gpa = gpa, .use_case = .{ .ledger = &over.ledger, .charts = over.charts.repository(), .transactions = unused() } };
    over.desk.application.mirror = .{ .gpa = gpa, .facade = over.local.facade() };
    try over.desk.example(.chart);
    try expect(over.desk.rect(screen.child("failure")).w > 0);
    try over.desk.draw();
}

const Stub = struct {
    entries: []const facades.Entry,

    fn facade(self: *Stub) facades.ChartFacade {
        return .{ .context = self, .list_fn = list, .create_fn = create, .change_fn = create, .freeze_fn = freeze, .remove_fn = remove };
    }

    fn list(context: *anyopaque, _: std.mem.Allocator) anyerror![]const facades.Entry {
        const self: *Stub = @ptrCast(@alignCast(context));
        return self.entries;
    }

    fn create(_: *anyopaque, _: std.mem.Allocator, _: facades.Spec) anyerror!?Refusal {
        return null;
    }

    fn freeze(_: *anyopaque, _: Id, _: bool) anyerror!?Refusal {
        return null;
    }

    fn remove(_: *anyopaque, _: std.mem.Allocator, _: Id) anyerror!?Refusal {
        return null;
    }
};

fn root(n: u32, type_: kind.Type) facades.Entry {
    return .{ .id = fixture.id(n), .parent = null, .name = "r", .type = type_, .depth = 0, .inactive = false };
}

test "a list without the five roots, or with one that is not a root, is no chart" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const four = [_]facades.Entry{ root(1, .asset), root(2, .liability), root(3, .equity), root(4, .income) };
    var stub: Stub = .{ .entries = &four };

    const mirrors = @import("infrastructure/ui/screens/facade/mirror.zig");
    var mirror: mirrors.Mirror = .{ .gpa = gpa, .facade = stub.facade() };
    defer mirror.deinit();
    mirror.sync(arena.allocator(), false);
    try std.testing.expectEqual(error.BadRoots, mirror.failure.?);

    const bank = [_]facades.Entry{root(1, .bank)};
    stub.entries = &bank;
    mirror.reload();
    mirror.sync(arena.allocator(), false);
    try std.testing.expectEqual(error.BadRoots, mirror.failure.?);
    try expect(mirror.ledger == null);

    const five = four ++ [_]facades.Entry{root(5, .expense)};
    stub.entries = &five;
    mirror.reload();
    mirror.sync(arena.allocator(), false);
    try expect(mirror.failure == null and mirror.ledger != null);
    try expect(try mirror.create(arena.allocator(), .{ .id = fixture.id(9), .name = "x", .type = .expense, .parent = null }) == null);
    try expect(try mirror.change(arena.allocator(), .{ .id = fixture.id(9), .name = "x", .type = .expense, .parent = null }) == null);
    // Without the facade of the transactions, their writes are refused.
    try std.testing.expectEqualStrings("storage.unavailable", (try mirror.removeTransaction(fixture.id(9))).?.key);
    const spec: @import("domain/ledger/reversal.zig").ReverseSpec = .{ .id = fixture.id(9), .source = .{ .random = std.testing.io } };
    try expect(try mirror.reverseTransaction(arena.allocator(), spec) != null);
    const legs = [_]@import("domain/ledger/transaction.zig").Leg{};
    try expect(try mirror.changeTransaction(arena.allocator(), .{ .id = fixture.id(9), .description = "x", .legs = &legs, .source = spec.source }) != null);
    const day: @import("domain/shared/date.zig").Date = .{ .year = 2026, .month = 12, .day = 1 };
    try expect(try mirror.createTransaction(arena.allocator(), .{ .id = fixture.id(9), .description = "x", .date = day, .legs = &legs, .source = spec.source }) != null);
}
