const std = @import("std");
const equal = std.testing.expectEqual;
const gpa = std.testing.allocator;

const fixture = @import("../domain/fixture.zig");
const locals = @import("infrastructure/ui/screens/facade/local/local_chart_facade.zig");
const memory = @import("memory_charts.zig");
const unused = @import("memory_transactions.zig").unused;

test "lists each root followed by its accounts, with the depth of each" {
    var ledger = try fixture.ledger(gpa);
    defer ledger.deinit();
    var charts: memory.MemoryCharts = .{};
    var local: locals.LocalChartFacade = .{ .gpa = gpa, .use_case = .{ .ledger = &ledger, .charts = charts.repository(), .transactions = unused() } };
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();

    const entries = try local.facade().list(arena.allocator());
    try equal(@as(u32, 1), charts.loads);
    try equal(ledger.chart.accounts.count(), entries.len);

    const kind = @import("domain/ledger/kind.zig");
    try equal(kind.Type.asset, entries[0].type);
    try equal(@as(u8, 0), entries[0].depth);
    for (entries) |entry| {
        if (!std.mem.eql(u8, &entry.id, &fixture.rent)) continue;
        try equal(@as(u8, 2), entry.depth);
        try std.testing.expectEqualSlices(u8, &fixture.housing, &entry.parent.?);
    }
}

test "a repository that fails fails the listing and keeps the chart" {
    var ledger = try fixture.ledger(gpa);
    defer ledger.deinit();
    const before = ledger.chart.accounts.count();
    var charts: memory.MemoryCharts = .{ .fail = true };
    var local: locals.LocalChartFacade = .{ .gpa = gpa, .use_case = .{ .ledger = &ledger, .charts = charts.repository(), .transactions = unused() } };
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();

    try std.testing.expectError(error.NoDatabase, local.facade().list(arena.allocator()));
    try equal(before, ledger.chart.accounts.count());
}

const Fixture = struct {
    ledger: @import("domain/ledger/ledger.zig").Ledger,
    charts: memory.MemoryCharts = .{},
    local: locals.LocalChartFacade = undefined,
    arena: std.heap.ArenaAllocator,

    fn open(self: *Fixture) !void {
        self.ledger = try fixture.ledger(gpa);
        self.arena = .init(gpa);
        self.charts = .{};
        self.local = .{ .gpa = gpa, .use_case = .{ .ledger = &self.ledger, .charts = self.charts.repository(), .transactions = unused() } };
    }

    fn close(self: *Fixture) void {
        self.arena.deinit();
        self.ledger.deinit();
    }
};

test "a new account is kept, and a refused one is not" {
    var f: Fixture = undefined;
    try f.open();
    defer f.close();
    const facade = f.local.facade();
    const scratch = f.arena.allocator();

    const added = fixture.id(900);
    try std.testing.expect(try facade.create(scratch, .{ .id = added, .name = "Padaria", .type = .expense, .parent = fixture.housing }) == null);
    try equal(@as(u32, 1), f.charts.saved);

    const refused = try facade.create(scratch, .{ .id = fixture.id(901), .name = "P", .type = .expense, .parent = fixture.housing });
    try std.testing.expect(refused != null);
    try equal(@as(u32, 1), f.charts.saved);
}

test "a change is kept, a freeze too, and a root cannot be frozen" {
    var f: Fixture = undefined;
    try f.open();
    defer f.close();
    const facade = f.local.facade();
    const scratch = f.arena.allocator();

    try std.testing.expect(try facade.change(scratch, .{ .id = fixture.market, .name = "Feira", .type = .expense, .parent = fixture.housing }) == null);
    try std.testing.expect(try facade.freeze(fixture.market, true) == null);
    try std.testing.expect(try facade.change(scratch, .{ .id = fixture.card, .name = "BTG", .type = .credit, .parent = fixture.cards, .closing_day = 5, .due_day = 12 }) == null);
    try std.testing.expect(try facade.change(scratch, .{ .id = fixture.id(7777), .name = "Nada", .type = .expense, .parent = fixture.housing }) != null);
    try equal(@as(u32, 3), f.charts.saved);
    try std.testing.expect(try facade.freeze(fixture.expense, true) != null);
    try equal(@as(u32, 3), f.charts.saved);
}

test "an account is removed with its subaccounts unless something points at it" {
    var f: Fixture = undefined;
    try f.open();
    defer f.close();
    const facade = f.local.facade();
    const scratch = f.arena.allocator();

    f.charts.used = 1;
    try std.testing.expect(try facade.remove(scratch, fixture.housing) != null);
    try equal(@as(u32, 0), f.charts.removed);

    f.charts.used = 0;
    try std.testing.expect(try facade.remove(scratch, fixture.housing) == null);
    try equal(@as(u32, 3), f.charts.removed);
    try std.testing.expect(try facade.remove(scratch, fixture.expense) != null);
}

test "a repository that fails fails the write" {
    var f: Fixture = undefined;
    try f.open();
    defer f.close();
    f.charts.fail = true;
    const scratch = f.arena.allocator();
    try std.testing.expectError(error.NoDatabase, f.local.facade().freeze(fixture.market, true));
    try std.testing.expectError(error.NoDatabase, f.local.facade().remove(scratch, fixture.market));
}
