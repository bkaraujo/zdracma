//! The facade of the Extrato and of Lançar over the use case: each call reads the ledger again, and every write that the
//! rules accept is kept.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const io = std.testing.io;

const fixture = @import("../domain/fixture.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const model = @import("domain/ledger/transaction.zig");
const locals = @import("infrastructure/ui/screens/facade/local/local_entry_facade.zig");
const charts = @import("memory_charts.zig");
const transactions = @import("memory_transactions.zig");

const Fixture = struct {
    ledger: ledgers.Ledger,
    charts: charts.MemoryCharts = .{},
    kept: transactions.MemoryTransactions,
    local: locals.LocalEntryFacade,
    arena: std.heap.ArenaAllocator,

    fn open(self: *Fixture) !void {
        self.ledger = try fixture.ledger(gpa);
        self.arena = .init(gpa);
        self.charts = .{};
        self.kept = .init(gpa);
        self.local = .{ .gpa = gpa, .use_case = .{ .ledger = &self.ledger, .charts = self.charts.repository(), .transactions = self.kept.repository() } };
    }

    fn close(self: *Fixture) void {
        self.kept.deinit();
        self.arena.deinit();
        self.ledger.deinit();
    }

    /// Mercado, 50,00 out of the bank on the 10th of December.
    fn market(self: *Fixture, id: u32) !?@import("domain/shared/refusal.zig").Refusal {
        const legs = [_]model.Leg{
            .{ .id = fixture.id(id + 1), .account = fixture.bank_a, .direction = .outgoing, .amount = .of(5000) },
            .{ .id = fixture.id(id + 2), .account = fixture.market, .direction = .incoming, .amount = .of(5000) },
        };
        return self.local.facade().create(self.arena.allocator(), .{
            .id = fixture.id(id),
            .description = "Mercado",
            .date = .{ .year = 2026, .month = 12, .day = 10 },
            .legs = &legs,
            .source = .{ .random = io },
        });
    }
};

test "a new transaction is kept and listed again, with the month closed" {
    var f: Fixture = undefined;
    try f.open();
    defer f.close();
    try expect(try f.market(900) == null);
    try equal(@as(u32, 1), f.kept.saved);

    f.kept.closed_month = .{ .year = 2026, .month = 10 };
    const listed = try f.local.facade().list(f.arena.allocator());
    try equal(@as(usize, 1), listed.transactions.len);
    try std.testing.expectEqualStrings("Mercado", listed.transactions[0].shown());
    try expect(listed.transactions[0].realized);
    try equal(@as(u8, 10), listed.closed.?.month);
    try equal(@as(u32, 2), f.charts.loads);
}

test "what the rules refuse is not kept" {
    var f: Fixture = undefined;
    try f.open();
    defer f.close();
    const legs = [_]model.Leg{.{ .id = fixture.id(1), .account = fixture.bank_a, .direction = .outgoing, .amount = .of(10) }};
    const refused = try f.local.facade().create(f.arena.allocator(), .{
        .id = fixture.id(800),
        .description = "",
        .date = .{ .year = 2026, .month = 12, .day = 1 },
        .legs = &legs,
        .source = .{ .random = io },
    });
    try expect(refused != null);
    try equal(@as(u32, 0), f.kept.saved);
}

test "a change, a reversal and a removal are kept; a transaction that is not there is refused" {
    var f: Fixture = undefined;
    try f.open();
    defer f.close();
    const facade = f.local.facade();
    const scratch = f.arena.allocator();
    try expect(try f.market(900) == null);

    const legs = [_]model.Leg{
        .{ .id = fixture.id(901), .account = fixture.bank_a, .direction = .outgoing, .amount = .of(7000) },
        .{ .id = fixture.id(902), .account = fixture.market, .direction = .incoming, .amount = .of(7000) },
    };
    try expect(try facade.change(scratch, .{ .id = fixture.id(900), .description = "Feira", .legs = &legs, .source = .{ .random = io } }) == null);
    try equal(@as(u32, 2), f.kept.saved);
    try equal(@as(i64, 7000), f.kept.kept.find(fixture.id(900)).?.amount().cents);

    const days = [_]@import("domain/ledger/reversal.zig").Day{.{ .installment = 0, .day = .{ .year = 2026, .month = 12, .day = 12 } }};
    try expect(try facade.reverse(scratch, .{ .id = fixture.id(900), .days = &days, .source = .{ .random = io } }) == null);
    try equal(model.Status.whole, f.kept.kept.find(fixture.id(900)).?.status());

    try expect(try facade.remove(fixture.id(900)) == null);
    try equal(@as(u32, 1), f.kept.removed);
    try expect(try facade.remove(fixture.id(900)) != null);
    try equal(@as(u32, 1), f.kept.removed);
}

test "a storage that fails fails the call, and the ledger stays as it was" {
    var f: Fixture = undefined;
    try f.open();
    defer f.close();
    try expect(try f.market(900) == null);
    const facade = f.local.facade();

    f.kept.fail_closed = true;
    try std.testing.expectError(error.NoDatabase, facade.list(f.arena.allocator()));
    f.kept.fail_closed = false;
    _ = try facade.list(f.arena.allocator());

    f.kept.fail = true;
    try std.testing.expectError(error.NoDatabase, facade.remove(fixture.id(900)));
    try equal(@as(usize, 1), f.ledger.transactions.all().len);

    // Loaded, then the write fails: nothing changes in memory.
    const use_case = f.local.use_case;
    f.kept.fail = false;
    try use_case.loadLedger(gpa);
    f.kept.fail = true;
    try std.testing.expectError(error.NoDatabase, use_case.removeTransaction(fixture.id(900)));
    try equal(@as(usize, 1), f.ledger.transactions.all().len);
    const legs = [_]model.Leg{
        .{ .id = fixture.id(951), .account = fixture.bank_a, .direction = .outgoing, .amount = .of(1) },
        .{ .id = fixture.id(952), .account = fixture.market, .direction = .incoming, .amount = .of(1) },
    };
    const day: @import("domain/shared/date.zig").Date = .{ .year = 2026, .month = 12, .day = 1 };
    const created = use_case.createTransaction(f.arena.allocator(), .{ .id = fixture.id(950), .description = "X", .date = day, .legs = &legs, .source = .{ .random = io } });
    try std.testing.expectError(error.NoDatabase, created);
    try expect(f.ledger.transactions.find(fixture.id(950)) == null);
}
