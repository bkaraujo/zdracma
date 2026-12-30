const std = @import("std");

test "the lock makes a thread wait for the one holding it" {
    const concurrency = @import("concurrency.zig");
    var lock: concurrency.Lock = .{};
    lock.acquire();
    const Waiter = struct {
        fn run(held: *concurrency.Lock, got: *std.atomic.Value(bool)) void {
            held.acquire();
            got.store(true, .release);
            held.release();
        }
    };
    var got: std.atomic.Value(bool) = .init(false);
    const thread = try std.Thread.spawn(.{}, Waiter.run, .{ &lock, &got });
    std.Io.Threaded.global_single_threaded.io().sleep(.fromMilliseconds(20), .awake) catch {};
    try std.testing.expect(!got.load(.acquire));
    lock.release();
    thread.join();
    try std.testing.expect(got.load(.acquire));
}
