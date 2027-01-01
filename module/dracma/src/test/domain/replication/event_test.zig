//! The clock, the binary of events and the reduction of them.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const fixture = @import("../fixture.zig");
const bank = fixture.bank_a;
const market = fixture.market;
const charts = @import("domain/ledger.zig").chart;
const model = @import("domain/ledger.zig").transaction;
const events = @import("domain/replication.zig").event;
const Event = events.Event;
const Payload = events.Payload;
const hlcs = @import("domain/replication.zig").hlc;
const reduce = @import("domain/replication.zig").reduce;
const replicas = @import("domain/replication.zig").replica;
const snapshot = @import("domain/replication.zig").snapshot;
const Id = @import("domain/shared.zig").id.Id;
const codec = @import("infrastructure/persistence.zig").codec;

const ledger_id = fixture.id(1000);
const desktop = fixture.id(2001);
const phone = fixture.id(2002);
const roots = [5]Id{ fixture.asset, fixture.liability, fixture.equity, fixture.income, fixture.expense };
fn event(n: u32, device: Id, payload: Payload) Event {
    return .{ .header = .{ .id = fixture.id(5000 + n), .ledger = ledger_id, .device = device, .hlc = .{ .wall_ms = n } }, .payload = payload };
}

fn account(id: Id, parent: ?Id, t: @import("domain/ledger.zig").kind.Type, name: []const u8) charts.Account {
    return .{ .id = id, .parent = parent, .type = t, .name = name };
}

const purchase = [_]model.Leg{
    .{ .id = fixture.id(1), .account = bank, .direction = .outgoing, .amount = .of(100), .realized = true },
    .{ .id = fixture.id(2), .account = market, .direction = .incoming, .amount = .of(100), .realized = true, .memo = "Pão" },
};

fn paid(id: u32, month: u8, legs: []const model.Leg) model.Transaction {
    return .{ .id = fixture.id(id), .date = .{ .year = 2026, .month = month, .day = 5 }, .description = "Compra", .legs = legs };
}

/// A ledger with a bank and a market, then whatever `more`.
fn history(arena: std.mem.Allocator, more: []const Event) ![]const Event {
    const base = [_]Event{
        event(1, desktop, .{ .ledger_created = .{ .roots = roots } }),
        event(2, desktop, .{ .account_created = account(fixture.banks, fixture.asset, .asset, "Bancos") }),
        event(3, desktop, .{ .account_created = account(bank, fixture.banks, .bank, "Banco A") }),
        event(4, desktop, .{ .account_created = account(fixture.housing, fixture.expense, .expense, "Moradia") }),
        event(5, desktop, .{ .account_created = account(market, fixture.housing, .expense, "Mercado") }),
    };
    return std.mem.concat(arena, Event, &.{ &base, more });
}

fn hash(arena: std.mem.Allocator, replica: *const replicas.Replica) !u64 {
    var out: std.Io.Writer.Allocating = .init(arena);
    for (try snapshot.state(arena, replica)) |payload| {
        try codec.encode(&out.writer, .{ .header = .{ .id = @splat(0), .ledger = @splat(0), .device = @splat(0), .hlc = .{} }, .payload = payload });
    }
    return std.hash.Wyhash.hash(0, out.written());
}

test "orders the stamps of a device" {
    var clock: hlcs.Clock = .{};
    try equal(hlcs.Hlc{ .wall_ms = 1000, .counter = 0 }, try clock.tick(1000));
    try equal(hlcs.Hlc{ .wall_ms = 1000, .counter = 1 }, try clock.tick(1000));
    try equal(hlcs.Hlc{ .wall_ms = 1000, .counter = 2 }, try clock.tick(900));
    try equal(hlcs.Hlc{ .wall_ms = 2000, .counter = 6 }, try clock.witness(.{ .wall_ms = 2000, .counter = 5 }, 1500));
    try equal(hlcs.Hlc{ .wall_ms = 3000, .counter = 0 }, try clock.witness(.{ .wall_ms = 500, .counter = 9 }, 3000));
    try equal(hlcs.Hlc{ .wall_ms = 3000, .counter = 1 }, try clock.witness(.{ .wall_ms = 500 }, 100));
    try equal(hlcs.Hlc{ .wall_ms = 3000, .counter = 8 }, try clock.witness(.{ .wall_ms = 3000, .counter = 7 }, 100));
    clock.last.counter = std.math.maxInt(u16);
    try std.testing.expectError(error.ClockOverflow, clock.tick(3000));
    try std.testing.expectError(error.ClockOverflow, clock.witness(.{}, 0));
    try std.testing.expectError(error.ClockOverflow, clock.witness(.{ .wall_ms = 4000, .counter = std.math.maxInt(u16) }, 0));
}

fn roundTrip(payload: Payload) !void {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var first: std.Io.Writer.Allocating = .init(arena.allocator());
    try codec.encode(&first.writer, event(7, phone, payload));
    const decoded = try codec.decode(arena.allocator(), first.written());
    var second: std.Io.Writer.Allocating = .init(arena.allocator());
    try codec.encode(&second.writer, decoded);
    try std.testing.expectEqualSlices(u8, first.written(), second.written());
}

test "writes and reads back every payload" {
    var whole = paid(7, 11, &purchase);
    whole.name = "Padaria";
    whole.note = "à vista";
    try roundTrip(.{ .ledger_created = .{ .roots = roots } });
    try roundTrip(.{ .account_created = account(bank, fixture.banks, .bank, "Água") });
    try roundTrip(.{ .account_changed = .{ .id = bank, .parent = null, .name = "", .type = .bank, .closing_day = 3, .due_day = 10 } });
    try roundTrip(.{ .account_frozen = .{ .id = bank, .inactive = true } });
    try roundTrip(.{ .account_deleted = .{ .account = bank } });
    try roundTrip(.{ .transaction_written = whole });
    try roundTrip(.{ .transaction_held = paid(7, 11, &.{}) });
    try roundTrip(.{ .transaction_deleted = .{ .id = bank } });
    try roundTrip(.{ .conflict_discarded = .{ .id = bank } });
    try roundTrip(.{ .ledger_closed = .{ .period = .{ .year = 2026, .month = 9 }, .seen = &.{.{ .device = phone, .hlc = 5 }} } });
}

test "locks the format" {
    var buffer: [128]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    const header: events.Header = .{ .id = @splat(1), .ledger = @splat(2), .device = @splat(3), .hlc = .{ .wall_ms = 1, .counter = 2 } };
    try codec.encode(&w, .{ .header = header, .payload = .{ .account_created = account(@splat(4), @splat(5), .bank, "Ab") } });
    const expected = [_]u8{ 1, 2 } ++ @as([16]u8, @splat(1)) ++ @as([16]u8, @splat(2)) ++ @as([16]u8, @splat(3)) ++
        [_]u8{ 2, 0, 1, 0, 0, 0, 0, 0 } ++ @as([16]u8, @splat(4)) ++ [_]u8{ 0, 0, 0, 0, 1 } ++ @as([16]u8, @splat(5)) ++
        [_]u8{ 2, 0, 'A', 'b', 0, 0, 0, 0 };
    try std.testing.expectEqualSlices(u8, &expected, w.buffered());
}

fn decodes(bytes: []const u8) !void {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    _ = try codec.decode(arena.allocator(), bytes);
}

/// The bytes of an event of `payload`, to be damaged.
fn encoded(arena: std.mem.Allocator, payload: Payload) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(arena);
    try codec.encode(&out.writer, event(1, phone, payload));
    return out.written();
}

test "refuses bytes that are not an event" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const good = try encoded(a, .{ .account_frozen = .{ .id = bank, .inactive = true } });
    try std.testing.expectError(error.Truncated, decodes(good[0 .. good.len - 1]));
    try std.testing.expectError(error.Trailing, decodes(try std.mem.concat(a, u8, &.{ good, "x" })));
    good[good.len - 1] = 2;
    try std.testing.expectError(error.Invalid, decodes(good));
    good[0] = 9;
    try std.testing.expectError(error.UnknownVersion, decodes(good));
    good[0] = 1;
    good[1] = 99;
    try std.testing.expectError(error.UnknownEvent, decodes(good));
    const payload = 2 + 48 + 8;
    const named = try encoded(a, .{ .account_created = account(bank, null, .bank, "ab") });
    named[named.len - 6] = 0xff;
    try std.testing.expectError(error.Invalid, decodes(named));
    const long = try encoded(a, .{ .account_created = account(bank, null, .bank, "ab") });
    long[payload + 16 + 4 + 1 + 1] = 0xff;
    try std.testing.expectError(error.Invalid, decodes(long));
    const typed = try encoded(a, .{ .account_created = account(bank, null, .bank, "") });
    typed[payload + 16 + 4 + 1 + 2] = 200;
    try std.testing.expectError(error.Invalid, decodes(typed));
    const dated = try encoded(a, .{ .transaction_written = paid(1, 1, &.{}) });
    for ([_]u8{ 0x7f, 0x80 }) |high| {
        dated[payload + 16 + 8 + 1 + 9 + 1 + 3] = high;
        try std.testing.expectError(error.Invalid, decodes(dated));
    }
}

test "reads an installment written past the year 9999 as of its last day" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var late = paid(1, 1, &purchase);
    late.date = .{ .year = 10000, .month = 1, .day = 31 };
    const decoded = try codec.decode(a, try encoded(a, .{ .transaction_written = late }));
    try equal(@import("commons/time.zig").date.greatest, decoded.payload.transaction_written.date);
}

test "refuses to write what doesn't fit" {
    var buffer: [8192]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    const long: []const u8 = &@as([2001]u8, @splat('x'));
    try std.testing.expectError(error.Invalid, codec.encode(&w, event(1, phone, .{ .account_created = account(bank, null, .bank, long) })));
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const seen = try arena.allocator().alloc(events.Seen, 70000);
    var out: std.Io.Writer.Allocating = .init(arena.allocator());
    try std.testing.expectError(error.Invalid, codec.encode(&out.writer, event(1, phone, .{ .ledger_closed = .{ .period = null, .seen = seen } })));
}

test "reduces to the same state in any order, repeated or not" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const list = try history(a, &.{
        event(10, desktop, .{ .transaction_written = paid(1, 9, &purchase) }),
        event(11, phone, .{ .transaction_written = paid(2, 10, &purchase) }),
        event(12, phone, .{ .account_changed = account(bank, fixture.banks, .bank, "Banco Z") }),
        event(13, desktop, .{ .transaction_written = paid(1, 8, &purchase) }),
        event(14, desktop, .{ .account_frozen = .{ .id = market, .inactive = true } }),
        event(15, phone, .{ .transaction_deleted = .{ .id = fixture.id(2) } }),
        event(16, desktop, .{ .transaction_written = paid(2, 10, &purchase) }),
        event(17, desktop, .{ .ledger_closed = .{ .period = .{ .year = 2026, .month = 8 }, .seen = &.{.{ .device = desktop, .hlc = std.math.maxInt(u64) }} } }),
    });
    var expected = try reduce.reduce(gpa, list);
    defer expected.deinit();
    try equal(@as(usize, 1), expected.ledger.transactions.all().len);
    try equal(@as(u8, 8), expected.ledger.transactions.all()[0].date.month);
    var random: std.Random.DefaultPrng = .init(7);
    const shuffled = try std.mem.concat(a, Event, &.{ list, list });
    for (0..50) |_| {
        random.random().shuffle(Event, shuffled);
        var replica = try reduce.reduce(gpa, shuffled);
        defer replica.deinit();
        try equal(try hash(a, &expected), try hash(a, &replica));
    }
    var restored = try snapshot.restore(gpa, ledger_id, try snapshot.state(a, &expected));
    defer restored.deinit();
    try equal(try hash(a, &expected), try hash(a, &restored));
    try std.testing.expectError(error.NoLedger, snapshot.restore(gpa, ledger_id, &.{}));
    try std.testing.expectError(error.NoLedger, snapshot.restore(gpa, ledger_id, &.{.{ .transaction_deleted = .{ .id = bank } }}));
    try std.testing.expectError(error.NoLedger, reduce.reduce(gpa, list[1..]));
}

test "receives only what comes after" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var replica = try reduce.reduce(gpa, try history(a, &.{}));
    defer replica.deinit();
    const new = event(20, phone, .{ .transaction_written = paid(1, 9, &purchase) });
    try equal(.applied, try reduce.receive(&replica, a, new));
    try equal(.repeated, try reduce.receive(&replica, a, new));
    try equal(.stale, try reduce.receive(&replica, a, event(6, phone, .{ .transaction_deleted = .{ .id = bank } })));
    var other = event(30, phone, .{ .transaction_deleted = .{ .id = bank } });
    other.header.ledger = bank;
    try equal(.foreign, try reduce.receive(&replica, a, other));
}

test "lets the deletion win and holds what has nowhere to go" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const list = try history(a, &.{
        event(10, desktop, .{ .transaction_written = paid(1, 9, &purchase) }),
        event(11, desktop, .{ .transaction_deleted = .{ .id = fixture.id(3) } }),
        event(12, phone, .{ .transaction_written = paid(3, 9, &purchase) }),
        event(13, desktop, .{ .account_deleted = .{ .account = market } }),
        event(14, phone, .{ .transaction_written = paid(2, 9, &purchase) }),
        event(15, phone, .{ .account_changed = account(market, fixture.housing, .expense, "Feira") }),
        event(16, phone, .{ .account_created = account(market, fixture.housing, .expense, "Feira") }),
        event(17, phone, .{ .account_frozen = .{ .id = market, .inactive = true } }),
        event(18, phone, .{ .account_deleted = .{ .account = market } }),
        event(19, phone, .{ .account_created = account(fixture.games, market, .expense, "Jogos") }),
    });
    var replica = try reduce.reduce(gpa, list);
    defer replica.deinit();
    try equal(@as(usize, 0), replica.ledger.transactions.all().len);
    try equal(@as(usize, 2), replica.held.all().len);
    try expect(replica.ledger.chart.find(market) == null and replica.ledger.chart.find(fixture.games) == null);
    var restored = try snapshot.restore(gpa, ledger_id, try snapshot.state(a, &replica));
    defer restored.deinit();
    try equal(try hash(a, &replica), try hash(a, &restored));
    try equal(.applied, try reduce.receive(&restored, a, event(40, phone, .{ .transaction_deleted = .{ .id = fixture.id(1) } })));
    try equal(@as(usize, 1), restored.held.all().len);
}

test "moves to the destination what is written on a deleted account" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const list = try history(a, &.{
        event(6, desktop, .{ .account_created = account(fixture.rent, fixture.housing, .expense, "Aluguel") }),
        event(7, desktop, .{ .account_created = account(fixture.games, fixture.housing, .expense, "Jogos") }),
        event(10, desktop, .{ .transaction_written = paid(1, 9, &purchase) }),
        event(13, desktop, .{ .account_deleted = .{ .account = market, .rebase = fixture.rent } }),
        event(14, phone, .{ .transaction_written = paid(2, 9, &purchase) }),
        event(15, desktop, .{ .account_deleted = .{ .account = fixture.rent, .rebase = fixture.games } }),
        event(16, phone, .{ .transaction_written = paid(3, 9, &purchase) }),
    });
    var replica = try reduce.reduce(gpa, list);
    defer replica.deinit();
    try equal(@as(usize, 3), replica.ledger.transactions.all().len);
    for (replica.ledger.transactions.all()) |transaction| try equal(fixture.games, transaction.legs[1].account);
    var restored = try snapshot.restore(gpa, ledger_id, try snapshot.state(a, &replica));
    defer restored.deinit();
    try equal(try hash(a, &replica), try hash(a, &restored));
    for ([_]Id{ fixture.id(999), fixture.housing, fixture.games }) |gone| {
        var each = try reduce.reduce(gpa, list);
        defer each.deinit();
        _ = try reduce.receive(&each, a, event(50, phone, .{ .account_deleted = .{ .account = fixture.housing, .rebase = gone } }));
        try equal(@as(usize, 3), each.held.all().len);
    }
}

test "keeps the parent of a move that would make a cycle" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const list = try history(a, &.{
        event(10, desktop, .{ .account_created = account(fixture.leisure, fixture.expense, .expense, "Lazer") }),
        event(11, desktop, .{ .account_changed = account(fixture.housing, fixture.leisure, .expense, "Casa") }),
        event(12, phone, .{ .account_changed = account(fixture.leisure, fixture.housing, .expense, "Diversão") }),
        event(13, phone, .{ .account_changed = account(fixture.leisure, fixture.id(999), .expense, "Diversão") }),
        event(14, phone, .{ .account_changed = account(fixture.expense, null, .expense, "Despesas") }),
    });
    var replica = try reduce.reduce(gpa, list);
    defer replica.deinit();
    const leisure = replica.ledger.chart.get(fixture.leisure);
    try equal(fixture.expense, leisure.parent.?);
    try std.testing.expectEqualStrings("Diversão", leisure.name);
    try std.testing.expectEqualStrings("Despesas", replica.ledger.chart.get(fixture.expense).name);
}

test "holds a writing that the closing did not see" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var closer = try reduce.reduce(gpa, try history(a, &.{event(10, desktop, .{ .transaction_written = paid(1, 9, &purchase) })}));
    defer closer.deinit();
    const period: @import("commons/time.zig").date.YearMonth = .{ .year = 2026, .month = 9 };
    const close = event(30, desktop, .{ .ledger_closed = .{ .period = period, .seen = try closer.versions(a) } });
    const list = try history(a, &.{
        event(10, desktop, .{ .transaction_written = paid(1, 9, &purchase) }),
        event(20, phone, .{ .transaction_written = paid(2, 9, &purchase) }),
        close,
        event(40, phone, .{ .transaction_written = paid(3, 9, &purchase) }),
        event(41, phone, .{ .transaction_written = paid(4, 10, &purchase) }),
    });
    var replica = try reduce.reduce(gpa, list);
    defer replica.deinit();
    try equal(@as(usize, 2), replica.ledger.transactions.all().len);
    try equal(@as(usize, 2), replica.held.all().len);
    var later = paid(1, 9, &purchase);
    later.note = "nota";
    _ = try reduce.receive(&replica, a, event(50, phone, .{ .transaction_written = later }));
    try equal(@as(usize, 2), replica.held.all().len);
    _ = try reduce.receive(&replica, a, event(51, phone, .{ .transaction_written = paid(1, 10, &purchase) }));
    try equal(@as(usize, 3), replica.held.all().len);
    _ = try reduce.receive(&replica, a, event(52, desktop, .{ .ledger_closed = .{ .period = null } }));
    _ = try reduce.receive(&replica, a, event(53, phone, .{ .transaction_written = paid(3, 9, &purchase) }));
    try equal(@as(usize, 2), replica.held.all().len);
    _ = try reduce.receive(&replica, a, event(54, desktop, .{ .ledger_closed = .{ .period = period } }));
    try equal(@as(usize, 1), replica.ledger.transactions.all().len);
}

test "discarding a conflict takes only what was held; the transaction as it was stays" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var edited = paid(1, 9, &purchase);
    edited.legs = &.{};
    var replica = try reduce.reduce(gpa, try history(a, &.{
        event(10, desktop, .{ .transaction_written = paid(1, 9, &purchase) }),
        event(11, desktop, .{ .ledger_closed = .{ .period = .{ .year = 2026, .month = 9 }, .seen = &.{.{ .device = desktop, .hlc = std.math.maxInt(u64) }} } }),
        event(20, phone, .{ .transaction_written = edited }),
        event(21, phone, .{ .transaction_written = paid(2, 9, &purchase) }),
    }));
    defer replica.deinit();
    try equal(@as(usize, 2), replica.held.all().len);
    for ([_]u32{ 1, 2 }, 30..) |id, at| {
        try equal(.applied, try reduce.receive(&replica, a, event(@intCast(at), desktop, .{ .conflict_discarded = .{ .id = fixture.id(id) } })));
    }
    try equal(@as(usize, 0), replica.held.all().len);
    try equal(@as(usize, 1), replica.ledger.transactions.all().len);
    try equal(purchase.len, replica.ledger.transactions.find(fixture.id(1)).?.legs.len);
    var restored = try snapshot.restore(gpa, ledger_id, try snapshot.state(a, &replica));
    defer restored.deinit();
    try equal(try hash(a, &replica), try hash(a, &restored));
}

fn fails(allocator: std.mem.Allocator) !void {
    var arena: std.heap.ArenaAllocator = .init(allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const list = try history(a, &.{
        event(10, desktop, .{ .transaction_written = paid(1, 9, &purchase) }),
        event(11, desktop, .{ .ledger_closed = .{ .period = .{ .year = 2026, .month = 9 } } }),
        event(12, desktop, .{ .account_deleted = .{ .account = market } }),
    });
    var replica = try reduce.reduce(allocator, list);
    defer replica.deinit();
    var restored = try snapshot.restore(allocator, ledger_id, try snapshot.state(a, &replica));
    restored.deinit();
    _ = try codec.decode(a, try encoded(a, list[6].payload));
}

test "survives the lack of memory" {
    try std.testing.checkAllAllocationFailures(gpa, fails, .{});
}

test "covers the corners of merging" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try expect(Event.before({}, event(1, desktop, .{ .transaction_deleted = .{ .id = bank } }), event(1, phone, .{ .transaction_deleted = .{ .id = bank } })));
    var replica = try reduce.reduce(gpa, try history(a, &.{}));
    defer replica.deinit();
    try reduce.apply(&replica, a, event(2, desktop, .{ .transaction_held = paid(1, 9, &purchase) }));
    try reduce.apply(&replica, a, event(3, desktop, .{ .account_created = account(fixture.games, null, .expense, "Solta") }));
    try equal(@as(usize, 1), replica.held.all().len);
    try equal(@as(u64, (hlcs.Hlc{ .wall_ms = 5 }).value()), replica.last.hlc);
    try replica.redirects.put(replica.arena.allocator(), bank, market);
    try replica.redirects.put(replica.arena.allocator(), market, bank);
    _ = replica.redirected(bank);
    var restored = try snapshot.restore(gpa, ledger_id, &.{
        .{ .ledger_created = .{ .roots = roots } },
        .{ .ledger_created = .{ .roots = roots } },
        .{ .account_frozen = .{ .id = fixture.asset, .inactive = true } },
        .{ .account_changed = account(fixture.asset, null, .asset, "Ativo") },
        .{ .account_deleted = .{ .account = bank } },
        .{ .transaction_written = paid(1, 9, &purchase) },
    });
    defer restored.deinit();
    try reduce.apply(&restored, a, event(60, desktop, .{ .ledger_closed = .{ .period = .{ .year = 2026, .month = 9 } } }));
    try equal(@as(usize, 1), restored.ledger.transactions.all().len);
}

test "keeps the budgets of accounts that are there" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const items = [_]@import("domain/ledger.zig").budgets.Item{.{ .account = market, .month = 5, .amount = .of(9) }};
    const list = try history(a, &.{
        event(6, desktop, .{ .account_created = account(fixture.rent, fixture.housing, .expense, "Aluguel") }),
        event(7, desktop, .{ .budget_saved = .{ .year = 2027, .items = &items } }),
        event(8, desktop, .{ .account_deleted = .{ .account = market, .rebase = fixture.rent } }),
        event(9, phone, .{ .budget_saved = .{ .year = 2028, .items = &items } }),
        event(10, phone, .{ .account_deleted = .{ .account = fixture.rent } }),
        event(11, phone, .{ .budget_saved = .{ .year = 2029, .items = &items } }),
    });
    var replica = try reduce.reduce(gpa, list[0 .. list.len - 2]);
    defer replica.deinit();
    for ([_]u16{ 2027, 2028 }) |year| try equal(fixture.rent, replica.ledger.budgets.get(year).items[0].account);
    var restored = try snapshot.restore(gpa, ledger_id, try snapshot.state(a, &replica));
    defer restored.deinit();
    try equal(try hash(a, &replica), try hash(a, &restored));
    var later = try reduce.reduce(gpa, list);
    defer later.deinit();
    try equal(@as(usize, 0), later.ledger.budgets.get(2029).items.len);
    try roundTrip(.{ .budget_saved = .{ .year = 2027, .items = &items } });
}

test "keeps projects, groups and items across devices" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const project = fixture.id(3001);
    const group = fixture.id(3101);
    const item = fixture.id(3201);
    var linked = purchase;
    linked[1].item = item;
    const saved: Payload = .{ .item_saved = .{ .id = item, .project = project, .account = market, .description = "Tinta", .expected = .of(5) } };
    const list = try history(a, &.{
        event(6, desktop, .{ .group_saved = .{ .id = group, .name = "Eventos" } }),
        event(7, desktop, .{ .project_saved = .{ .id = project, .name = "Obras", .group = group } }),
        event(8, desktop, saved),
        event(9, desktop, .{ .transaction_written = paid(1, 9, &linked) }),
        event(10, desktop, .{ .project_archived = .{ .project = project, .on = .{ .year = 2027, .month = 1, .day = 9 } } }),
        event(11, desktop, .{ .project_archived = .{ .project = item, .on = .{ .year = 2027, .month = 1, .day = 9 } } }),
    });
    var replica = try reduce.reduce(gpa, list);
    defer replica.deinit();
    try equal(item, replica.ledger.transactions.all()[0].legs[1].item.?);
    try expect(replica.ledger.projects.isArchived(project) and !replica.ledger.projects.isArchived(item));
    var restored = try snapshot.restore(gpa, ledger_id, try snapshot.state(a, &replica));
    defer restored.deinit();
    try equal(try hash(a, &replica), try hash(a, &restored));
    for ([_]Payload{
        .{ .item_deleted = .{ .id = item } },
        .{ .group_deleted = .{ .id = group } },
        .{ .project_deleted = .{ .id = project } },
        .{ .project_saved = .{ .id = project, .name = "Obras", .group = group } },
        .{ .group_saved = .{ .id = group, .name = "Eventos" } },
        saved,
        .{ .transaction_written = paid(2, 9, &linked) },
    }, 0..) |payload, n| {
        _ = try reduce.receive(&restored, a, event(@intCast(20 + n), phone, payload));
    }
    try equal(@as(usize, 0), restored.ledger.projects.projects.count() + restored.ledger.projects.items.count());
    try equal(@as(usize, 0), restored.ledger.projects.groups.count());
    for (restored.ledger.transactions.all()) |transaction| try expect(transaction.legs[1].item == null);
    _ = try reduce.receive(&restored, a, event(40, phone, .{ .project_saved = .{ .id = fixture.id(3002), .name = "Festa", .group = group } }));
    try expect(restored.ledger.projects.projects.get(fixture.id(3002)).?.group == null);
    try reduce.apply(&restored, a, event(41, phone, saved));
    var again = try snapshot.restore(gpa, ledger_id, try snapshot.state(a, &restored));
    defer again.deinit();
    try equal(try hash(a, &restored), try hash(a, &again));
    _ = try reduce.receive(&restored, a, event(50, phone, .{ .project_saved = .{ .id = fixture.id(3003), .name = "Solta" } }));
    try @import("domain/replication.zig").reduce.apply_projects.apply(&restored, a, .{ .transaction_deleted = .{ .id = bank } });
    try ignoresDeletions();
}

fn ignoresDeletions() !void {
    var restored = try snapshot.restore(gpa, ledger_id, &.{
        .{ .ledger_created = .{ .roots = roots } },
        .{ .project_deleted = .{ .id = bank } },
        .{ .group_deleted = .{ .id = bank } },
        .{ .item_deleted = .{ .id = bank } },
    });
    restored.deinit();
}

test "keeps the rules of accounts that are there" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const id = fixture.id(4001);
    const rule: Payload = .{ .rule_saved = .{ .id = id, .prefix = "PADARIA", .category = market, .uses = 2 } };
    var replica = try reduce.reduce(gpa, try history(a, &.{
        event(6, desktop, .{ .account_created = account(fixture.rent, fixture.housing, .expense, "Aluguel") }),
        event(7, desktop, rule),
        event(8, desktop, .{ .account_deleted = .{ .account = market, .rebase = fixture.rent } }),
        event(9, phone, rule),
    }));
    defer replica.deinit();
    try equal(fixture.rent, replica.ledger.rules.map.get(id).?.category);
    var restored = try snapshot.restore(gpa, ledger_id, try snapshot.state(a, &replica));
    defer restored.deinit();
    try equal(try hash(a, &replica), try hash(a, &restored));
    _ = try reduce.receive(&restored, a, event(20, phone, .{ .account_deleted = .{ .account = fixture.rent } }));
    _ = try reduce.receive(&restored, a, event(21, phone, rule));
    try equal(@as(usize, 0), restored.ledger.rules.map.count());
    _ = try reduce.receive(&restored, a, event(22, phone, .{ .rule_deleted = .{ .id = id } }));
    _ = try reduce.receive(&restored, a, event(23, phone, rule));
    var again = try snapshot.restore(gpa, ledger_id, &.{ .{ .ledger_created = .{ .roots = roots } }, .{ .rule_deleted = .{ .id = id } } });
    defer again.deinit();
    try expect(again.deleted.contains(id));
}

test "a rule whose category was deleted keeps the description and the note it has" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const id = fixture.id(4002);
    const rule: Payload = .{ .rule_saved = .{ .id = id, .prefix = "PADARIA", .category = market, .description = "Pão", .note = "Café" } };
    const loose: Payload = .{ .rule_saved = .{ .id = fixture.id(4003), .prefix = "LOJA", .note = "Conferir" } };
    var replica = try reduce.reduce(gpa, try history(a, &.{
        event(6, desktop, rule),
        event(7, desktop, loose),
        event(8, desktop, .{ .account_deleted = .{ .account = market } }),
        // It comes from who had not heard of the deletion yet.
        event(9, phone, rule),
    }));
    defer replica.deinit();
    const kept = replica.ledger.rules.map.get(id).?;
    try expect(kept.category == null);
    try std.testing.expectEqualStrings("Pão", kept.description.?);
    try std.testing.expectEqualStrings("Café", kept.note.?);
    try std.testing.expectEqualStrings("Conferir", replica.ledger.rules.map.get(fixture.id(4003)).?.note.?);
    var restored = try snapshot.restore(gpa, ledger_id, try snapshot.state(a, &replica));
    defer restored.deinit();
    try equal(try hash(a, &replica), try hash(a, &restored));
}
