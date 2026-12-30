const std = @import("std");

const Ring = @import("concurrency/ring/types.zig").Ring;

test "keeps the order and refuses past its capacity" {
    var ring = try Ring(u32).init(std.testing.allocator, 3);
    defer ring.deinit(std.testing.allocator);
    try std.testing.expectEqual(4, ring.capacity());
    try std.testing.expectEqual(null, ring.pop());
    for (0..4) |n| try std.testing.expect(ring.push(@intCast(n)));
    try std.testing.expect(!ring.push(9));
    for (0..4) |n| try std.testing.expectEqual(@as(u32, @intCast(n)), ring.pop());
    try std.testing.expectEqual(null, ring.pop());
}

test "goes round many laps" {
    var ring = try Ring(usize).init(std.testing.allocator, 0);
    defer ring.deinit(std.testing.allocator);
    try std.testing.expectEqual(2, ring.capacity());
    for (0..100) |n| {
        try std.testing.expect(ring.push(n));
        try std.testing.expectEqual(n, ring.pop());
    }
}

test "retries a swap it lost" {
    var ring = try Ring(u8).init(std.testing.allocator, 2);
    defer ring.deinit(std.testing.allocator);

    const atomics = @import("concurrency/atomics.zig");
    atomics.forced_failures.store(1, .monotonic);
    try std.testing.expect(ring.push(7));
    atomics.forced_failures.store(1, .monotonic);
    try std.testing.expectEqual(7, ring.pop());
    try std.testing.expectEqual(0, atomics.forced_failures.load(.monotonic));
}

test "refuses a size it cannot hold" {
    try std.testing.expectError(error.OutOfMemory, Ring(u8).init(std.testing.allocator, std.math.maxInt(usize)));
}

const Stress = struct {
    ring: *Ring(u64),
    sum: std.atomic.Value(u64) = .init(0),
    taken: std.atomic.Value(u64) = .init(0),

    const per_producer = 20_000;
    const producers = 4;

    fn produce(self: *Stress, base: u64) void {
        var n: u64 = 0;
        while (n < per_producer) {
            if (self.ring.push(base + n)) n += 1 else std.Thread.yield() catch {};
        }
    }

    fn consume(self: *Stress) void {
        while (self.taken.load(.monotonic) < per_producer * producers) {
            const value = self.ring.pop() orelse {
                std.Thread.yield() catch {};
                continue;
            };
            _ = self.sum.fetchAdd(value, .monotonic);
            _ = self.taken.fetchAdd(1, .monotonic);
        }
    }
};

test "loses and repeats nothing under many threads" {
    var ring = try Ring(u64).init(std.testing.allocator, 64);
    defer ring.deinit(std.testing.allocator);
    var stress = Stress{ .ring = &ring };
    var threads: [8]std.Thread = undefined;
    for (threads[0..Stress.producers], 0..) |*thread, n| {
        thread.* = try std.Thread.spawn(.{}, Stress.produce, .{ &stress, n * 1_000_000 });
    }
    for (threads[Stress.producers..]) |*thread| thread.* = try std.Thread.spawn(.{}, Stress.consume, .{&stress});
    for (&threads) |*thread| thread.join();
    var expected: u64 = 0;
    for (0..Stress.producers) |p| {
        for (0..Stress.per_producer) |n| expected += p * 1_000_000 + n;
    }
    try std.testing.expectEqual(expected, stress.sum.load(.monotonic));
}
