const std = @import("std");
const equal = std.testing.expectEqual;
const strings = std.testing.expectEqualStrings;

const processes = @import("infrastructure/health/process.zig");

test "the recent warnings of the log, the newest first; none without the ring" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const recents = @import("commons/logger/recent_channel.zig");
    var recent: recents.RecentChannel = .{};
    recent.channel().write("2026-12-21 10:41:57.123456 \x1b[1mWARN   \x1b[0m concurrency - pool main: lent");
    recent.channel().write("2026-12-21 10:41:58.123456 \x1b[1mERROR  \x1b[0m dracma - failed: Broken");
    var process: processes.Process = .{ .io = std.testing.io, .started_ms = 0, .started_text = @splat(' '), .recent = &recent };
    const notices = try process.notices(arena.allocator());
    try equal(@as(usize, 2), notices.len);
    try strings("10:41:58", notices[0].time);
    try equal(@import("domain/admin/health.zig").NoticeLevel.failure, notices[0].level);
    try strings("dracma", notices[0].origin);
    try strings("pool main: lent", notices[1].text);
    process.recent = null;
    try equal(@as(usize, 0), (try process.notices(arena.allocator())).len);
}

test "the start as the screen shows it, and the memory resident of /proc/self/statm" {
    try strings("19/12/2026 06:30", &processes.startedText("2026-12-19 06:30:11.000000"));
    try equal(@as(?u64, 3 * 4096), processes.rssOf("100 3 2 1 0 5 0\n", 4096));
    try equal(@as(?u64, null), processes.rssOf("", 4096));
    try equal(@as(?u64, null), processes.rssOf("100", 4096));
    try equal(@as(?u64, null), processes.rssOf("100 x", 4096));
}
