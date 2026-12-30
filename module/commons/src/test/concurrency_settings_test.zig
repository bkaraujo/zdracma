const std = @import("std");

const concurrency = @import("concurrency.zig");

extern "c" fn setenv(name: [*:0]const u8, value: [*:0]const u8, overwrite: c_int) c_int;

test "set parses numbers and booleans, any case" {
    var s = concurrency.PoolSettings{};
    try std.testing.expect(s.set("MAX_SIZE", "25"));
    try std.testing.expect(s.set("idle_timeout_ms", "0"));
    try std.testing.expect(s.set("validate_on_acquire", "OFF"));
    try std.testing.expectEqual(25, s.max_size);
    try std.testing.expectEqual(0, s.idle_timeout_ms);
    try std.testing.expect(!s.validate_on_acquire);
    try std.testing.expect(s.set("validate_on_acquire", "yes"));
    try std.testing.expect(s.validate_on_acquire);
    try std.testing.expect(s.set("validate_on_acquire", "false"));
    try std.testing.expect(s.set("validate_on_acquire", "1"));
    try std.testing.expect(s.validate_on_acquire);
}

test "set rejects what does not fit" {
    var s = concurrency.PoolSettings{};
    try std.testing.expect(!s.set("max_size", "many"));
    try std.testing.expect(!s.set("max_size", "-1"));
    try std.testing.expect(!s.set("validate_on_acquire", "maybe"));
    try std.testing.expect(!s.set("colour", "red"));
    try std.testing.expectEqual(10, s.max_size);
}

test "normalized keeps one connection and min_idle within the size" {
    const s = (concurrency.PoolSettings{ .max_size = 0, .min_idle = 4 }).normalized();
    try std.testing.expectEqual(1, s.max_size);
    try std.testing.expectEqual(1, s.min_idle);
    const ok = (concurrency.PoolSettings{ .max_size = 8, .min_idle = 2 }).normalized();
    try std.testing.expectEqual(8, ok.max_size);
    try std.testing.expectEqual(2, ok.min_idle);
}

test "variable names" {
    var buffer: [128]u8 = undefined;

    const settings = @import("concurrency/object_pool/settings.zig");
    try std.testing.expectEqualStrings("DRACMA_POOL_MAX_SIZE", settings.variable(&buffer, "", "max_size"));
    try std.testing.expectEqualStrings("DRACMA_POOL_MAIN_DB_MIN_IDLE", settings.variable(&buffer, "main.db", "min_idle"));
    var tiny: [8]u8 = undefined;
    try std.testing.expectEqual(0, settings.variable(&tiny, "", "max_size").len);
}

test "the environment overrides defaults; a named pool overrides all pools" {
    _ = setenv("DRACMA_POOL_MAX_SIZE", "20", 1);
    _ = setenv("DRACMA_POOL_TESTPOOL_MAX_SIZE", "40", 1);
    _ = setenv("DRACMA_POOL_MIN_IDLE", "bogus", 1);
    _ = setenv("DRACMA_POOL_ACQUIRE_TIMEOUT_MS", "1500", 1);
    const other = concurrency.PoolSettings.fromEnvironment("other");
    const named = concurrency.PoolSettings.fromEnvironment("testpool");
    try std.testing.expectEqual(20, other.max_size);
    try std.testing.expectEqual(40, named.max_size);
    try std.testing.expectEqual(0, named.min_idle);
    try std.testing.expectEqual(1500, named.acquire_timeout_ms);
    const long_name = @as([200]u8, @splat('x'));
    try std.testing.expectEqual(20, concurrency.PoolSettings.fromEnvironment(&long_name).max_size);
}
