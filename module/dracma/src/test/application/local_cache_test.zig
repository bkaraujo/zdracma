//! The local facades with a shared cache (standalone): the chart is read alone, the transactions when first asked for,
//! each once until its ttl passes, and a write that fails drops both.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const io = std.testing.io;

const fixture = @import("../domain/fixture.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const chart_locals = @import("infrastructure/ui/screens/facade/local/local_chart_facade.zig");
const entry_locals = @import("infrastructure/ui/screens/facade/local/local_entry_facade.zig");
const charts = @import("memory_charts.zig");
const transactions = @import("memory_transactions.zig");

const Fixture = struct {
    ledger: ledgers.Ledger,
    charts: charts.MemoryCharts = .{},
    kept: transactions.MemoryTransactions,
    cache: chart_locals.LocalChartFacade.Cache = .{},
    chart: chart_locals.LocalChartFacade,
    entries: entry_locals.LocalEntryFacade,
    arena: std.heap.ArenaAllocator,

    fn open(self: *Fixture) !void {
        self.ledger = try fixture.ledger(gpa);
        self.arena = .init(gpa);
        self.charts = .{};
        self.kept = .init(gpa);
        self.cache = .{};
        const use_case: @import("application/usecases/ledger_use_case.zig").LedgerUseCase = .{
            .ledger = &self.ledger,
            .charts = self.charts.repository(),
            .transactions = self.kept.repository(),
        };
        self.chart = .{ .gpa = gpa, .use_case = use_case, .cache = &self.cache };
        self.entries = .{ .gpa = gpa, .use_case = use_case, .cache = &self.cache };
    }

    fn close(self: *Fixture) void {
        self.kept.deinit();
        self.arena.deinit();
        self.ledger.deinit();
    }

    fn market(self: *Fixture, id: u32) !?@import("domain/shared/refusal.zig").Refusal {
        const model = @import("domain/ledger/transaction.zig");
        const legs = [_]model.Leg{
            .{ .id = fixture.id(id + 1), .account = fixture.bank_a, .direction = .outgoing, .amount = .of(5000) },
            .{ .id = fixture.id(id + 2), .account = fixture.market, .direction = .incoming, .amount = .of(5000) },
        };
        return self.entries.facade().create(self.arena.allocator(), .{
            .id = fixture.id(id),
            .description = "Mercado",
            .date = .{ .year = 2026, .month = 12, .day = 10 },
            .legs = &legs,
            .source = .{ .random = io },
        });
    }
};

test "the chart is read alone; the transactions only when asked for, and then both stay, kept by the writes" {
    var f: Fixture = undefined;
    try f.open();
    defer f.close();
    const scratch = f.arena.allocator();

    _ = try f.chart.facade().list(scratch);
    _ = try f.chart.facade().list(scratch);
    try equal(@as(u32, 1), f.charts.loads);
    try equal(@as(u32, 0), f.kept.loads);
    try expect(f.cache.chart.loaded and !f.cache.transactions.loaded);

    _ = try f.entries.facade().list(scratch);
    try equal(@as(u32, 1), f.kept.loads);
    try expect(f.cache.chart.loaded and f.cache.transactions.loaded);
    const reads = f.charts.loads;
    _ = try f.entries.facade().list(scratch);
    _ = try f.chart.facade().list(scratch);
    try equal(reads, f.charts.loads);
    try equal(@as(u32, 1), f.kept.loads);

    try expect(try f.market(900) == null);
    try expect(try f.chart.facade().freeze(fixture.market, true) == null);
    const listed = try f.entries.facade().list(scratch);
    try equal(@as(usize, 1), listed.transactions.len);
    try equal(reads, f.charts.loads);
    try equal(@as(u32, 1), f.kept.loads);
}

test "a refusal keeps the cache; a write that fails drops it, and the next call reads again" {
    var f: Fixture = undefined;
    try f.open();
    defer f.close();
    const scratch = f.arena.allocator();
    _ = try f.chart.facade().list(scratch);

    try expect(try f.chart.facade().freeze(fixture.expense, true) != null);
    try expect(f.cache.chart.loaded);

    f.charts.fail = true;
    try std.testing.expectError(error.NoDatabase, f.chart.facade().freeze(fixture.market, true));
    try expect(!f.cache.chart.loaded);
    f.charts.fail = false;
    _ = try f.entries.facade().list(scratch);
    try expect(f.cache.chart.loaded and f.cache.transactions.loaded);
    try equal(@as(u32, 2), f.charts.loads);

    try expect(try f.market(900) == null);
    f.kept.fail = true;
    try std.testing.expectError(error.NoDatabase, f.entries.facade().remove(fixture.id(900)));
    try expect(!f.cache.chart.loaded and !f.cache.transactions.loaded);
    f.kept.fail = false;
    _ = try f.chart.facade().list(scratch);
    try expect(f.cache.chart.loaded);
}

test "a first load that fails is tried again" {
    var f: Fixture = undefined;
    try f.open();
    defer f.close();
    f.charts.fail = true;
    try std.testing.expectError(error.NoDatabase, f.chart.facade().list(f.arena.allocator()));
    try expect(!f.cache.chart.loaded);
    f.charts.fail = false;
    _ = try f.entries.facade().list(f.arena.allocator());
    try expect(f.cache.transactions.loaded);
}

test "without a cache a write that fails just fails" {
    var f: Fixture = undefined;
    try f.open();
    defer f.close();
    f.chart.cache = null;
    f.entries.cache = null;
    f.charts.fail_save = true;
    try std.testing.expectError(error.NoDatabase, f.chart.facade().freeze(fixture.market, true));
    try expect(try f.market(900) == null);
    f.kept.fail_write = true;
    try std.testing.expectError(error.NoDatabase, f.entries.facade().remove(fixture.id(900)));
    try expect(!f.cache.transactions.loaded);
}

var now: i64 = 0;

fn fakeClock() i64 {
    return now;
}

test "the chart and the transactions are each read again once the ttl has passed since they were read" {
    var f: Fixture = undefined;
    try f.open();
    defer f.close();
    const scratch = f.arena.allocator();
    now = 1000;
    f.cache.clock = fakeClock;
    f.cache.ttl_ms = 500;

    _ = try f.chart.facade().list(scratch);
    try equal(@as(u32, 1), f.charts.loads);
    now = 1200;
    _ = try f.entries.facade().list(scratch);
    try equal(@as(u32, 1), f.kept.loads);
    try equal(@as(u32, 2), f.charts.loads);
    now = 1600;
    _ = try f.chart.facade().list(scratch);
    _ = try f.entries.facade().list(scratch);
    try equal(@as(u32, 2), f.charts.loads);
    try equal(@as(u32, 1), f.kept.loads);
    now = 1800;
    _ = try f.chart.facade().list(scratch);
    try equal(@as(u32, 3), f.charts.loads);
    _ = try f.entries.facade().list(scratch);
    try equal(@as(u32, 2), f.kept.loads);
    now = 100;
    _ = try f.entries.facade().list(scratch);
    try equal(@as(u32, 2), f.kept.loads);
}

test "a ttl of zero reads on every call" {
    var f: Fixture = undefined;
    try f.open();
    defer f.close();
    now = 7;
    f.cache.clock = fakeClock;
    f.cache.ttl_ms = 0;
    _ = try f.chart.facade().list(f.arena.allocator());
    _ = try f.chart.facade().list(f.arena.allocator());
    try equal(@as(u32, 2), f.charts.loads);
}
