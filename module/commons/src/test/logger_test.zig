const std = @import("std");
const logger = @import("logger.zig");
const core = @import("logger/core.zig");
const console_channel = @import("logger/console_channel.zig");
const memory_channel = @import("logger/memory_channel.zig");

const MemoryChannel = memory_channel.MemoryChannel;

/// The logger is shared: each test starts it from the same state, writing to a fresh memory channel.
fn begin(sink: *MemoryChannel) void {
    sink.* = MemoryChannel.init(std.testing.allocator);
    logger.setChannel(sink.channel());
    logger.setLevel(.info);
    logger.clearScopeLevels();
}

/// Gives the console back to the logger before the channel goes away.
fn end(sink: *MemoryChannel) void {
    logger.setChannel(console_channel.console);
    sink.deinit();
}

test "emits the messages that reach the level" {
    var sink: MemoryChannel = undefined;
    begin(&sink);
    defer end(&sink);
    logger.debug("test.a", "hidden {d}", .{1});
    logger.info("test.a", "shown {d}", .{2});
    logger.@"error"("test.a", "failed", .{});
    try std.testing.expectEqual(2, sink.count());
    try std.testing.expect(std.mem.indexOf(u8, sink.line(0), "INFO") != null);
    try std.testing.expect(std.mem.endsWith(u8, sink.line(0), "test.a - shown 2"));
    try std.testing.expect(std.mem.endsWith(u8, sink.line(1), "test.a - failed"));
}

test "a scope overrides the global level" {
    var sink: MemoryChannel = undefined;
    begin(&sink);
    defer end(&sink);
    try logger.setScopeLevel("test.noisy", .verbose);
    try logger.setScopeLevel("test.quiet", .off);
    logger.verbose("test.noisy.deep", "seen", .{});
    logger.fatal("test.quiet", "silenced", .{});
    logger.warn("test.other", "seen too", .{});
    try std.testing.expectEqual(2, sink.count());
    try std.testing.expectEqual(.verbose, logger.scopeLevel("test.noisy.deep"));
    logger.removeScopeLevel("test.quiet");
    try std.testing.expect(logger.enabled(.fatal, "test.quiet"));
}

test "off silences everything and the level is readable" {
    var sink: MemoryChannel = undefined;
    begin(&sink);
    defer end(&sink);
    logger.setLevel(.off);
    try std.testing.expectEqual(.off, logger.level());
    logger.fatal("test.a", "nothing", .{});
    try std.testing.expectEqual(0, sink.count());
}

test "every level has a function" {
    var sink: MemoryChannel = undefined;
    begin(&sink);
    defer end(&sink);
    logger.setLevel(.verbose);
    logger.verbose("t", "v", .{});
    logger.trace("t", "t", .{});
    logger.debug("t", "d", .{});
    logger.info("t", "i", .{});
    logger.warn("t", "w", .{});
    logger.@"error"("t", "e", .{});
    logger.fatal("t", "f", .{});
    try std.testing.expectEqual(7, sink.count());
}

test "long messages are cut, and every channel gets the line" {
    var sink: MemoryChannel = undefined;
    begin(&sink);
    defer end(&sink);
    var extra = MemoryChannel.init(std.testing.allocator);
    defer extra.deinit();
    try logger.addChannel(extra.channel());
    defer logger.removeChannel(extra.channel());
    const long: [4000]u8 = @splat('x');
    logger.info("t", "{s}", .{&long});
    try std.testing.expectEqual(1, sink.count());
    try std.testing.expectEqual(1, extra.count());
    try std.testing.expect(sink.line(0).len < 2600);
    extra.clear();
    try std.testing.expectEqual(0, extra.count());
    try std.testing.expectEqualStrings("", extra.line(0));
}

test "a removed channel gets nothing; removing one that is not there changes nothing" {
    var sink: MemoryChannel = undefined;
    begin(&sink);
    defer end(&sink);
    var extra = MemoryChannel.init(std.testing.allocator);
    defer extra.deinit();
    try logger.addChannel(extra.channel());
    logger.removeChannel(extra.channel());
    logger.removeChannel(extra.channel());
    logger.info("t", "only the sink", .{});
    try std.testing.expectEqual(1, sink.count());
    try std.testing.expectEqual(0, extra.count());
}

test "there is a limit of channels" {
    var sink: MemoryChannel = undefined;
    begin(&sink);
    defer end(&sink);
    var extra = MemoryChannel.init(std.testing.allocator);
    defer extra.deinit();
    var added: usize = 1;
    while (added < core.max_channels) : (added += 1) try logger.addChannel(extra.channel());
    try std.testing.expectError(error.TooManyChannels, logger.addChannel(extra.channel()));
}

test "a memory channel keeps no line it has no memory for" {
    var failing = std.testing.FailingAllocator.init(std.testing.allocator, .{ .fail_index = 0 });
    var sink = MemoryChannel.init(failing.allocator());
    defer sink.deinit();
    sink.channel().write("lost: no memory for the copy");
    try std.testing.expectEqual(0, sink.count());
}

test "a memory channel frees the copy of a line it cannot list" {
    var failing = std.testing.FailingAllocator.init(std.testing.allocator, .{ .fail_index = 1 });
    var sink = MemoryChannel.init(failing.allocator());
    defer sink.deinit();
    sink.channel().write("lost: no memory for the list");
    try std.testing.expectEqual(0, sink.count());
}
