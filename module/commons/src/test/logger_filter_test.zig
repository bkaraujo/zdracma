const std = @import("std");
const filter_module = @import("logger/filter.zig");

const LogFilter = filter_module.LogFilter;

test "without scopes the global level answers" {
    var filter = LogFilter.init(std.testing.allocator, .info);
    defer filter.deinit();
    try std.testing.expect(!filter.hasScopes());
    try std.testing.expectEqual(.info, filter.effective("commons.uuid"));
    filter.setGlobal(.warn);
    try std.testing.expectEqual(.warn, filter.effective("commons.uuid"));
}

test "a scope inherits the closest configured prefix" {
    var filter = LogFilter.init(std.testing.allocator, .info);
    defer filter.deinit();
    try filter.setScope("commons", .debug);
    try filter.setScope("commons.uuid", .@"error");
    try std.testing.expectEqual(.@"error", filter.effective("commons.uuid"));
    try std.testing.expectEqual(.@"error", filter.effective("commons.uuid.v4"));
    try std.testing.expectEqual(.debug, filter.effective("commons.logger"));
    try std.testing.expectEqual(.info, filter.effective("client.main"));
}

test "changes invalidate the cached answers" {
    var filter = LogFilter.init(std.testing.allocator, .info);
    defer filter.deinit();
    try filter.setScope("commons", .debug);
    try std.testing.expectEqual(.debug, filter.effective("commons.uuid"));
    try filter.setScope("commons", .trace);
    try std.testing.expectEqual(.trace, filter.effective("commons.uuid"));
    filter.removeScope("commons");
    try std.testing.expectEqual(.info, filter.effective("commons.uuid"));
    try filter.setScope("commons", .warn);
    filter.clearScopes();
    try std.testing.expect(!filter.hasScopes());
    try std.testing.expectEqual(.info, filter.effective("commons.uuid"));
}
