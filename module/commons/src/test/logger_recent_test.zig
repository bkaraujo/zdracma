const std = @import("std");
const equal = std.testing.expectEqual;
const strings = std.testing.expectEqualStrings;

const recents = @import("logger/recent_channel.zig");
const RecentChannel = recents.RecentChannel;

const warn = "2026-12-21 10:41:57.123456 \x1b[38;2;244;208;63mWARN   \x1b[0m concurrency - pool main: 1 connection(s) lent";
const failed = "2026-12-21 10:41:58.000001 \x1b[38;2;241;76;76mERROR  \x1b[0m dracma.server - route failed: Broken";
const fatal = "2026-12-21 10:41:59.000001 \x1b[38;2;241;76;76mFATAL  \x1b[0m dracma - out of memory";
const info = "2026-12-21 10:42:00.000001 \x1b[38;2;37;217;107mINFO   \x1b[0m dracma - listening";

test "keeps the warnings and errors, the newest first, and leaves the rest out" {
    var recent: RecentChannel = .{};
    const channel = recent.channel();
    channel.write(warn);
    channel.write(info);
    channel.write(failed);
    channel.write(fatal);
    var out: [recents.capacity]recents.Entry = undefined;
    const kept = recent.recent(&out);
    try equal(@as(usize, 3), kept);
    try strings("10:41:59", &out[0].time);
    try equal(@import("logger/types.zig").LogLevel.fatal, out[0].level);
    try strings("dracma.server", out[1].scope());
    try strings("route failed: Broken", out[1].message());
    try equal(@import("logger/types.zig").LogLevel.warn, out[2].level);
    try strings("concurrency", out[2].scope());
}

test "the ring keeps the last ones; a line not in the logger's form is left out" {
    var recent: RecentChannel = .{};
    for (0..recents.capacity + 3) |_| recent.channel().write(warn);
    recent.channel().write(failed);
    var out: [recents.capacity]recents.Entry = undefined;
    try equal(@as(usize, recents.capacity), recent.recent(&out));
    try strings("route failed: Broken", out[0].message());
    for ([_][]const u8{ "short", "2026-12-21 10:41:57.123456 no reset here at all", "2026-12-21 10:41:57.123456 WARN\x1b[0m x - y", "2026-12-21 10:41:57.123456 \x1b[1mWARN   \x1b[0m no dash" }) |line| {
        try std.testing.expect(recents.parse(line) == null);
    }
}

test "a long message is cut where it fits, not in the middle of a character" {
    var text: [300]u8 = undefined;
    @memset(&text, 'a');
    @memcpy(text[recents.message_max - 1 ..][0..2], "é");
    const line = try std.fmt.allocPrint(std.testing.allocator, "2026-12-21 10:41:57.123456 \x1b[1mWARN   \x1b[0m s - {s}", .{text});
    defer std.testing.allocator.free(line);
    const entry = recents.parse(line).?;
    try equal(@as(usize, recents.message_max - 1), entry.message().len);
}
