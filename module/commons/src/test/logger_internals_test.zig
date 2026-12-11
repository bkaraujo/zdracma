const std = @import("std");
const core = @import("logger/core.zig");
const config = @import("logger/config.zig");
const filter_module = @import("logger/filter.zig");
const memory_channel = @import("logger/memory_channel.zig");

const MemoryChannel = memory_channel.MemoryChannel;

test "a moment is written in the local time, or comes out empty" {
    var out: [core.timestamp_length]u8 = undefined;
    const text = core.formatMoment(0, &out);
    try std.testing.expectEqual(core.timestamp_length, text.len);
    try std.testing.expectEqual('-', text[4]);
    try std.testing.expectEqual(':', text[13]);
    try std.testing.expectEqualStrings("", core.formatMoment(std.math.maxInt(i64), &out));
    try std.testing.expectEqualStrings("", core.formatMoment(300_000_000_000, &out));
}

test "the layout of `tm` matches C" {
    try std.testing.expectEqual(56, @sizeOf(core.Tm));
}

test "a logger of its own delivers the lines to its channels" {
    var logger: core.Core = .{ .loaded = true };
    defer logger.filter.deinit();
    var sink = MemoryChannel.init(std.testing.allocator);
    defer sink.deinit();
    logger.setChannel(sink.channel());
    logger.emit(.info, "test", "hello");
    try std.testing.expectEqual(1, sink.count());
    try std.testing.expect(std.mem.endsWith(u8, sink.line(0), "test - hello"));
}

test "an entry of the environment without a value is skipped" {
    var logger: core.Core = .{ .loaded = true };
    defer logger.filter.deinit();
    var sink = MemoryChannel.init(std.testing.allocator);
    defer sink.deinit();
    logger.setChannel(sink.channel());
    logger.applyVariable("DRACMA_LOG_LEVEL");
    try std.testing.expectEqual(0, sink.count());
}

test "removing a scope that was never set changes nothing" {
    var filter = filter_module.LogFilter.init(std.testing.allocator, .info);
    defer filter.deinit();
    filter.removeScope("test.unknown");
    try std.testing.expect(!filter.hasScopes());
}

test "the cache gives up quietly when memory is short" {
    for ([_]usize{ 2, 3 }) |fail_index| {
        var failing = std.testing.FailingAllocator.init(std.testing.allocator, .{ .fail_index = fail_index });
        var filter = filter_module.LogFilter.init(failing.allocator(), .info);
        defer filter.deinit();
        try filter.setScope("test", .debug);
        try std.testing.expectEqual(.debug, filter.effective("test.deep"));
        try std.testing.expectEqual(.debug, filter.effective("test.deep"));
    }
}

test "a scope that cannot be kept is reported invalid" {
    var failing = std.testing.FailingAllocator.init(std.testing.allocator, .{ .fail_index = 0 });
    var filter = filter_module.LogFilter.init(failing.allocator(), .info);
    defer filter.deinit();
    try std.testing.expectEqual(config.Outcome.invalid, config.entry(&filter, "DRACMA_LOG_LEVEL_TEST", "debug"));
}
