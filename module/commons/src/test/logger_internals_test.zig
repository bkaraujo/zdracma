const std = @import("std");

const MemoryChannel = @import("logger.zig").MemoryChannel;
const lines = @import("logger/core/line.zig");
const core = @import("logger/core/types.zig");
const filters = @import("logger/filter/types.zig");

test "a moment is written in the local time, or comes out empty" {
    var out: [core.timestamp_length]u8 = undefined;
    const text = lines.formatMoment(0, 123_456, &out);
    try std.testing.expectEqual(core.timestamp_length, text.len);
    try std.testing.expectEqual('-', text[4]);
    try std.testing.expectEqual(':', text[13]);
    try std.testing.expectEqual('.', text[19]);
    try std.testing.expectEqualStrings("123456", text[20..26]);
    try std.testing.expectEqualStrings("", lines.formatMoment(std.math.maxInt(i64), 0, &out));
    try std.testing.expectEqualStrings("", lines.formatMoment(300_000_000_000, 0, &out));
}

test "the layout of `tm` matches C" {
    try std.testing.expectEqual(56, @sizeOf(core.Tm));
}

test "a logger of its own delivers the lines to its channels" {
    var logger: core.Core = .{};
    defer logger.deinit();
    var sink = MemoryChannel.init(std.testing.allocator);
    defer sink.deinit();
    logger.setChannel(sink.channel());
    logger.emit(.info, "test", "hello");
    try std.testing.expectEqual(1, sink.count());
    try std.testing.expect(std.mem.endsWith(u8, sink.line(0), "test - hello"));
}

test "an entry of the environment without a value is skipped" {
    var logger: core.Core = .{};
    defer logger.deinit();
    var sink = MemoryChannel.init(std.testing.allocator);
    defer sink.deinit();
    logger.setChannel(sink.channel());
    logger.applyVariable("DRACMA_LOG_LEVEL");
    try std.testing.expectEqual(0, sink.count());
}

test "removing a scope that was never set changes nothing" {
    var filter = filters.LogFilter.init(std.testing.allocator, .info);
    defer filter.deinit();
    filter.removeScope("test.unknown");
    try std.testing.expect(!filter.hasScopes());
}

test "the cache gives up quietly when memory is short" {
    for ([_]usize{ 2, 3 }) |fail_index| {
        var failing = std.testing.FailingAllocator.init(std.testing.allocator, .{ .fail_index = fail_index });
        var filter = filters.LogFilter.init(failing.allocator(), .info);
        defer filter.deinit();
        try filter.setScope("test", .debug);
        try std.testing.expectEqual(.debug, filter.effective("test.deep"));
        try std.testing.expectEqual(.debug, filter.effective("test.deep"));
    }
}

test "a scope that cannot be kept is reported invalid" {
    var failing = std.testing.FailingAllocator.init(std.testing.allocator, .{ .fail_index = 0 });
    var filter = filters.LogFilter.init(failing.allocator(), .info);
    defer filter.deinit();

    const config = @import("logger/filter/config.zig");
    try std.testing.expectEqual(filters.Outcome.invalid, config.entry(&filter, "DRACMA_LOG_LEVEL_TEST", "debug"));
}

test "a moment in UTC is written as in the local layout" {
    var out: [core.timestamp_length]u8 = undefined;
    try std.testing.expectEqualStrings("1970-01-01 00:00:00.000000", lines.formatUtc(0, 0, &out));
    try std.testing.expectEqualStrings("2024-02-29 13:45:09.007890", lines.formatUtc(1_709_214_309, 7_890, &out));
    try std.testing.expectEqualStrings("", lines.formatUtc(-1, 0, &out));
    try std.testing.expectEqualStrings("", lines.formatUtc(std.math.maxInt(i64), 0, &out));
}

test "the variables of an environment map set the levels" {
    var logger: core.Core = .{};
    logger.init(std.testing.allocator);
    defer logger.deinit();
    var sink = MemoryChannel.init(std.testing.allocator);
    defer sink.deinit();
    logger.setChannel(sink.channel());
    var environ: std.process.Environ.Map = .init(std.testing.allocator);
    defer environ.deinit();
    try environ.put("DRACMA_LOG_LEVEL_MAPTEST", "trace");
    try environ.put("DRACMA_LOG_LEVEL_MAPBAD", "loud");
    try environ.put("HOME", "/nowhere");
    logger.useEnvironment(&environ);
    try std.testing.expectEqual(.trace, logger.scopeLevel("maptest.deep"));
    try std.testing.expectEqual(1, sink.count());
}

/// A channel that asks the logger for a level while it writes, from another thread, as any message does.
const Slow = struct {
    logger: *core.Core,
    asked: bool = false,

    fn write(context: ?*anyopaque, _: []const u8) void {
        const self: *Slow = @ptrCast(@alignCast(context.?));
        const thread = std.Thread.spawn(.{}, ask, .{self}) catch return;
        thread.join();
    }

    fn ask(self: *Slow) void {
        self.asked = self.logger.enabled(.@"error", "other");
    }
};

test "a channel still writing does not hold who asks for a level" {
    var logger: core.Core = .{};
    var slow: Slow = .{ .logger = &logger };
    logger.setChannel(.{ .context = &slow, .write_fn = &Slow.write });
    logger.emit(.info, "test", "line");
    try std.testing.expect(slow.asked);
}
