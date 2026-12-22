const std = @import("std");
const equal = std.testing.expectEqual;
const gpa = std.testing.allocator;

const buffers = @import("infrastructure/ui/platform/linux/buffers.zig");
const objects = @import("infrastructure/ui/platform/linux/objects.zig");
const compositor = @import("support/compositor.zig");

test "with no memory there is no buffer, and no buffer is released" {
    var memory: compositor.Memory = .{ .gpa = gpa };
    var pool: buffers.Buffers = .{ .source = memory.source() };
    try equal(@as(?buffers.Target, null), pool.acquire());
    try equal(false, pool.released(0));
    try equal(false, pool.released(5));
}

test "the memory is unmapped even when the requests cannot be written" {
    var memory: compositor.Memory = .{ .gpa = gpa };
    var pool: buffers.Buffers = .{ .source = memory.source() };
    var o: objects.Objects = try .init(gpa);
    defer o.deinit();

    const wire = @import("infrastructure/ui/platform/linux/wire.zig");
    var out: wire.Outbox = .{ .gpa = gpa };
    defer out.deinit();
    try pool.resize(.{ .objects = &o, .out = &out, .shm = 5 }, 4, 4);
    var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = 0 });
    var broken: wire.Outbox = .{ .gpa = failing.allocator() };
    pool.deinit(&broken);
    try equal(@as(u32, 1), memory.destroyed);
}

test "an object forgets its id; ids are not reused" {
    var o: objects.Objects = try .init(gpa);
    defer o.deinit();
    const first = try o.create(.surface);
    try equal(@as(?@import("infrastructure/ui/platform/linux/protocol.zig").Interface, .surface), o.get(first));
    o.remove(first);
    try equal(@as(?@import("infrastructure/ui/platform/linux/protocol.zig").Interface, null), o.get(first));
    try equal(first + 1, try o.create(.buffer));
}
