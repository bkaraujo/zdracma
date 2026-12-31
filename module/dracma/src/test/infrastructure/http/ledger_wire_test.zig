const std = @import("std");
const deep = std.testing.expectEqualDeep;
const expect = std.testing.expect;
const expectError = std.testing.expectError;

const events = @import("domain/replication.zig").event;
const Money = @import("domain/shared.zig").money.Money;
const wire = @import("infrastructure/http/wire/ledger_wire.zig");

fn id(n: u8) [16]u8 {
    return @splat(n);
}

const legs = [_]@import("domain/ledger.zig").transaction.Leg{
    .{ .id = id(20), .account = id(2), .direction = .outgoing, .amount = Money.of(1250), .installment = 2, .due = .{ .year = 2027, .month = 1, .day = 10 }, .realized = false, .kind = .refund, .memo = "mercado", .item = id(9) },
    .{ .id = id(21), .account = id(3), .direction = .incoming, .amount = Money.of(1250) },
};

const transaction: @import("domain/ledger.zig").transaction.Transaction = .{
    .id = id(10), .written = 7, .name = "PIX", .description = "Feira", .note = "nota", .date = .{ .year = 2026, .month = 12, .day = 19 },
    .installments = 3, .realized = false, .legs = &legs,
};

/// Every payload, as the domain has it.
const payloads = [_]events.Payload{
    .{ .ledger_created = .{ .roots = .{ id(1), id(2), id(3), id(4), id(5) } } },
    .{ .account_created = .{ .id = id(6), .sequence = 4, .parent = id(1), .name = "Nubank", .type = .credit, .closing_day = 3, .due_day = 10 } },
    .{ .account_changed = .{ .id = id(6), .parent = null, .name = "Ativo", .type = .asset, .inactive = true } },
    .{ .account_frozen = .{ .id = id(6), .inactive = true } },
    .{ .account_deleted = .{ .account = id(6), .rebase = id(7) } },
    .{ .account_deleted = .{ .account = id(6) } },
    .{ .transaction_written = transaction },
    .{ .transaction_held = transaction },
    .{ .transaction_deleted = .{ .id = id(10) } },
    .{ .conflict_discarded = .{ .id = id(10) } },
    .{ .ledger_closed = .{ .period = .{ .year = 2026, .month = 11 }, .seen = &.{.{ .device = id(8), .hlc = 99 }} } },
    .{ .ledger_closed = .{ .period = null } },
    .{ .budget_saved = .{ .year = 2027, .items = &.{.{ .account = id(4), .month = 2, .amount = Money.of(-300) }} } },
    .{ .project_saved = .{ .id = id(11), .name = "Reforma", .group = id(12) } },
    .{ .project_deleted = .{ .id = id(11) } },
    .{ .group_saved = .{ .id = id(12), .name = "Casa" } },
    .{ .group_deleted = .{ .id = id(12) } },
    .{ .item_saved = .{ .id = id(13), .project = id(11), .account = id(4), .description = "Piso", .expected = Money.of(500_00), .written = 2 } },
    .{ .item_deleted = .{ .id = id(13) } },
    .{ .rule_saved = .{ .id = id(14), .prefix = "UBER", .category = id(4), .uses = 5 } },
    .{ .rule_saved = .{ .id = id(15), .prefix = "IFOOD", .description = "iFood", .note = "Pedido" } },
    .{ .rule_deleted = .{ .id = id(14) } },
    .{ .project_archived = .{ .project = id(11), .on = .{ .year = 2026, .month = 6, .day = 1 } } },
    .{ .project_archived = .{ .project = id(11), .on = null } },
};

/// `value` encoded and decoded again.
fn again(arena: std.mem.Allocator, comptime T: type, value: T) !T {
    const protobuf = @import("commons/protobuf.zig");
    const bytes = try arena.alloc(u8, protobuf.encodedSize(value));
    var out = std.Io.Writer.fixed(bytes);
    try protobuf.encode(&out, value);
    return protobuf.decode(T, arena, bytes, .{});
}

test "every event of a ledger goes over the wire and comes back as it was" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const scratch = arena.allocator();
    for (payloads) |payload| {
        const back = try wire.payloadFrom(scratch, try again(scratch, wire.Payload, try wire.payloadOf(scratch, payload)));
        try deep(payload, back);
    }
    const state: wire.State = .{ .version = 3, .payloads = &.{try wire.payloadOf(scratch, payloads[0])} };
    try std.testing.expectEqual(@as(u64, 3), (try again(scratch, wire.State, state)).version);
    const change: wire.Change = .{ .version = 4 };
    try std.testing.expectEqual(@as(u64, 4), (try again(scratch, wire.Change, change)).version);
    try std.testing.expectEqual(@as(u64, 5), (try again(scratch, wire.Kept, .{ .version = 5 })).version);
}

test "a ledger of the leanest transactions fits the memory its bytes allow, however large" {
    const protobuf = @import("commons/protobuf.zig");
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const lean = [_]wire.Leg{ .{ .id = id(1), .account = id(2) }, .{ .id = id(3), .account = id(4) } };
    const payloads_sent: [1000]wire.Payload = @splat(.{ .change = .{ .transaction_written = .{ .id = id(5), .legs = &lean } } });
    const state: wire.State = .{ .version = 1, .payloads = &payloads_sent };
    const bytes = try a.alloc(u8, protobuf.encodedSize(state));
    var out = std.Io.Writer.fixed(bytes);
    try protobuf.encode(&out, state);
    const read = try protobuf.decode(wire.State, a, bytes, .{ .memory_base = 0 });
    try std.testing.expectEqual(1000, read.payloads.len);
}

test "what comes from the wire out of range is refused" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const scratch = arena.allocator();

    try expectError(error.Invalid, wire.payloadFrom(scratch, .{}));
    try expectError(error.Invalid, wire.payloadFrom(scratch, .{ .change = .{ .ledger_created = .{ .roots = &.{id(1)} } } }));
    try expectError(error.Invalid, wire.payloadFrom(scratch, .{ .change = .{ .account_created = .{ .closing_day = 300 } } }));
    try expectError(error.Invalid, wire.payloadFrom(scratch, .{ .change = .{ .transaction_written = .{ .date = 3_000_000 } } }));
    try expectError(error.Invalid, wire.payloadFrom(scratch, .{ .change = .{ .transaction_written = .{ .date = -800_000 } } }));
    try expectError(error.Invalid, wire.payloadFrom(scratch, .{ .change = .{ .ledger_closed = .{ .period = .{ .year = 2026, .month = 13 } } } }));
    try expectError(error.Invalid, wire.payloadFrom(scratch, .{ .change = .{ .ledger_closed = .{ .period = .{ .year = 2026, .month = 0 } } } }));
    for ([_]u32{ 0, 10_000, 70_000 }) |year| {
        try expectError(error.Invalid, wire.payloadFrom(scratch, .{ .change = .{ .ledger_closed = .{ .period = .{ .year = year, .month = 1 } } } }));
    }
    try expectError(error.Invalid, wire.payloadFrom(scratch, .{ .change = .{ .budget_saved = .{ .year = 70_000 } } }));
    try expect((try wire.day(0)).year == 1970);
}
