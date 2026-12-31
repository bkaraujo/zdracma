const std = @import("std");
const equal = std.testing.expectEqual;
const strings = std.testing.expectEqualStrings;

test "the report goes on the wire and comes back the same, levels and all" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const scratch = arena.allocator();

    const samples = @import("../../application/admin/samples.zig");
    const health = @import("application/admin.zig").health;
    const report = try health.report(scratch, samples.full);

    const wire = @import("infrastructure/http/wire/admin_wire.zig");
    const sent = try wire.of(scratch, report);
    const bytes = try @import("api.zig").encode(scratch, sent);
    const protobuf = @import("commons/protobuf.zig");
    const back = try wire.reportOf(scratch, try protobuf.decode(wire.Health, scratch, bytes, .{}));
    try strings(report.source, back.source);
    try equal(report.cards.len, back.cards.len);
    for (report.cards, back.cards) |card, came| {
        for (card.lines, came.lines) |line, line_back| {
            try strings(line.value, line_back.value);
            try equal(line.level, line_back.level);
        }
    }
    try equal(health.Level.problem, back.minutes[2].level);
    try strings(report.minutes[4].p99, back.minutes[4].p99);
    const with_notices = try health.report(scratch, samples.server);
    const notices = (try wire.reportOf(scratch, try wire.of(scratch, with_notices))).notices;
    try equal(health.NoticeLevel.failure, notices[0].level);
    try equal(health.NoticeLevel.warning, notices[1].level);
    try strings("route failed: Broken", notices[0].text);

    try equal(null, back.totals);
    var recalculated = report;
    recalculated.totals = .{ .when = "hoje, 09:05", .ledgers = "3", .fixed = "4", .duration = "0,42 s", .wrong = true };
    const last = try @import("api.zig").encode(scratch, try wire.of(scratch, recalculated));
    const came = (try wire.reportOf(scratch, try protobuf.decode(wire.Health, scratch, last, .{}))).totals.?;
    try std.testing.expectEqualDeep(recalculated.totals.?, came);
}
