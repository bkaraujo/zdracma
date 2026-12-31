const std = @import("std");
const strings = std.testing.expectEqualStrings;

test "the last recalculation as it shows: today by its time, another day by its date, the duration with 2 decimals" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const scratch = arena.allocator();

    const totals = @import("application/admin.zig").totals;
    const done: totals.Done = .{ .found = .{ .ledgers = 3 }, .at = "30/12/2026 09:05".*, .lasted_ms = 418 };
    const today = try totals.shown(scratch, done, "30/12/2026 23:59".*);
    try strings("hoje, 09:05", today.when);
    try strings("3", today.ledgers);
    try strings("0", today.fixed);
    try strings("0,42 s", today.duration);
    try std.testing.expect(!today.wrong);

    var wrong = done;
    wrong.found.fixed = 4;
    const after = try totals.shown(scratch, wrong, "31/12/2026 00:00".*);
    try strings("30/12/2026, 09:05", after.when);
    try strings("4", after.fixed);
    try std.testing.expect(after.wrong);
}
