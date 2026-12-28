const std = @import("std");

const modes = @import("mode.zig");

test "the argument names the mode" {
    try std.testing.expectEqual(.server, try modes.parse("server", .standalone));
    try std.testing.expectEqual(.client, try modes.parse("client", .standalone));
    try std.testing.expectEqual(.standalone, try modes.parse(null, .standalone));
    try std.testing.expectEqual(.server, try modes.parse("", .server));
    try std.testing.expectError(error.UnknownMode, modes.parse("daemon", .standalone));
}

test "without an argument the configuration says, else standalone" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqual(.server, try modes.configured(a, "dracma:\n  mode: server # client"));
    for ([_][]const u8{ "", "i18n: 1", "dracma:\n  client: 1" }) |text| {
        try std.testing.expectEqual(.standalone, try modes.configured(a, text));
    }
    try std.testing.expectError(error.UnknownMode, modes.configured(a, "dracma:\n  mode: 1"));
}

test "the log file has the mode and, but for standalone, the start of the process" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const equal = std.testing.expectEqualStrings;
    const moment = "2026-12-28 14:30:05.000000";
    try equal("dracma-server-20261228-143005.log", try modes.logName(a, .server, moment));
    try equal("dracma-client-20261228-143005.log", try modes.logName(a, .client, moment));
    try equal("dracma-standalone.log", try modes.logName(a, .standalone, moment));
    try equal("dracma-server.log", try modes.logName(a, .server, ""));
}
