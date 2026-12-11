const std = @import("std");
const config = @import("logger/config.zig");
const filter_module = @import("logger/filter.zig");
const logger = @import("logger.zig");
const core = @import("logger/core.zig");
const console_channel = @import("logger/console_channel.zig");
const memory_channel = @import("logger/memory_channel.zig");

extern "c" fn setenv(name: [*:0]const u8, value: [*:0]const u8, overwrite: c_int) c_int;

test "levels are parsed without regard to case" {
    try std.testing.expectEqual(.debug, config.parseLevel("DEBUG"));
    try std.testing.expectEqual(.@"error", config.parseLevel("Error"));
    try std.testing.expectEqual(.warn, config.parseLevel("warning"));
    try std.testing.expectEqual(null, config.parseLevel("loud"));
    try std.testing.expectEqual(null, config.parseLevel("a-level-name-too-long"));
}

test "underscores in a scope become dots" {
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("commons.uuid", config.scopeOf("COMMONS_UUID", &buffer));
    try std.testing.expectEqualStrings("", config.scopeOf("A_NAME_THAT_DOES_NOT_FIT", &buffer));
}

test "entries set the global level or a scope" {
    var filter = filter_module.LogFilter.init(std.testing.allocator, .info);
    defer filter.deinit();
    try std.testing.expectEqual(.applied, config.entry(&filter, "DRACMA_LOG_LEVEL", "warn"));
    try std.testing.expectEqual(.applied, config.entry(&filter, "DRACMA_LOG_LEVEL_COMMONS_UUID", "trace"));
    try std.testing.expectEqual(.warn, filter.effective("client.main"));
    try std.testing.expectEqual(.trace, filter.effective("commons.uuid.v4"));
}

test "other variables are ignored and bad ones are invalid" {
    var filter = filter_module.LogFilter.init(std.testing.allocator, .info);
    defer filter.deinit();
    try std.testing.expectEqual(.ignored, config.entry(&filter, "HOME", "debug"));
    try std.testing.expectEqual(.ignored, config.entry(&filter, "DRACMA_LOG_LEVELS", "debug"));
    try std.testing.expectEqual(.invalid, config.entry(&filter, "DRACMA_LOG_LEVEL", "loud"));
    try std.testing.expectEqual(.invalid, config.entry(&filter, "DRACMA_LOG_LEVEL_", "debug"));
    try std.testing.expectEqual(.info, filter.global);
}

test "the logger reads its variables from the environment" {
    var sink = memory_channel.MemoryChannel.init(std.testing.allocator);
    defer sink.deinit();
    logger.setChannel(sink.channel());
    defer logger.setChannel(console_channel.console);
    logger.clearScopeLevels();
    _ = setenv("DRACMA_LOG_LEVEL_ENVTEST_NOISY", "verbose", 1);
    _ = setenv("DRACMA_LOG_LEVEL_ENVTEST_BAD", "loud", 1);
    core.shared().loadEnvironment();
    try std.testing.expectEqual(.verbose, logger.scopeLevel("envtest.noisy.deep"));
    try std.testing.expectEqual(1, sink.count());
    try std.testing.expect(std.mem.endsWith(u8, sink.line(0), "invalid log level in DRACMA_LOG_LEVEL_ENVTEST_BAD: loud"));
    logger.clearScopeLevels();
}
