const std = @import("std");
const io = std.testing.io;

const concurrency = @import("concurrency.zig");

/// Counts its runs; when `gate` is given, waits for it first.
const Count = struct {
    task: concurrency.Task = .{ .run = run },
    runs: std.atomic.Value(u32) = .init(0),
    started: std.Io.Event = .unset,
    gate: ?*std.Io.Event = null,

    fn run(task: *concurrency.Task) void {
        const self: *Count = @fieldParentPtr("task", task);
        self.started.set(io);
        if (self.gate) |gate| gate.waitUncancelable(io);
        _ = self.runs.fetchAdd(1, .monotonic);
    }
};

/// Sets `event` after `ms`, from another thread.
fn later(event: *std.Io.Event, ms: u32) !std.Thread {
    const Later = struct {
        fn run(target: *std.Io.Event, wait: u32) void {
            std.Io.sleep(io, .fromMilliseconds(wait), .awake) catch {};
            target.set(io);
        }
    };
    return std.Thread.spawn(.{}, Later.run, .{ event, ms });
}

test "runs every task submitted before deinit" {
    var pool = try concurrency.ThreadPool.init(std.testing.allocator, io, .{ .size = 3, .queue = 16 });
    try pool.start();
    var gate: std.Io.Event = .unset;
    var slow = Count{ .gate = &gate };
    try pool.submit(&slow.task);
    const opener = try later(&gate, 20);
    defer opener.join();
    var counts: [8]Count = @splat(.{});
    for (&counts) |*count| try pool.submit(&count.task);
    pool.deinit();
    for (counts) |count| try std.testing.expectEqual(1, count.runs.load(.monotonic));
    try std.testing.expectEqual(1, slow.runs.load(.monotonic));
}

test "a full queue refuses, a closed pool too, and what was queued still runs" {
    var pool = try concurrency.ThreadPool.init(std.testing.allocator, io, .{ .size = 0, .queue = 2, .stack_kb = 0 });
    var counts: [3]Count = @splat(.{});
    try pool.submit(&counts[0].task);
    try pool.submit(&counts[1].task);
    try std.testing.expectError(error.Full, pool.submit(&counts[2].task));
    try std.testing.expectEqual(2, pool.pendingCount());
    try pool.start();
    pool.close();
    try std.testing.expectError(error.Closed, pool.submit(&counts[2].task));
    try std.testing.expectError(error.Closed, pool.submitWait(&counts[2].task));
    pool.deinit();
    try std.testing.expectEqual(1, counts[0].runs.load(.monotonic));
    try std.testing.expectEqual(1, counts[1].runs.load(.monotonic));
    try std.testing.expectEqual(0, counts[2].runs.load(.monotonic));
}

test "stats: the threads, how many run a task, and the tasks waiting for one" {
    var pool = try concurrency.ThreadPool.init(std.testing.allocator, io, .{ .size = 1, .queue = 4 });
    try std.testing.expectEqual(concurrency.ThreadPool.Stats{ .threads = 0, .busy = 0, .queued = 0, .queue_capacity = 4 }, pool.stats());
    try pool.start();
    var gate: std.Io.Event = .unset;
    var slow = Count{ .gate = &gate };
    try pool.submit(&slow.task);
    slow.started.waitUncancelable(io);
    var waiting = Count{};
    try pool.submit(&waiting.task);
    try std.testing.expectEqual(concurrency.ThreadPool.Stats{ .threads = 1, .busy = 1, .queued = 1, .queue_capacity = 4 }, pool.stats());
    gate.set(io);
    pool.deinit();
    try std.testing.expectEqual(1, waiting.runs.load(.monotonic));
}

test "a pool never started drops what was queued" {
    var pool = try concurrency.ThreadPool.init(std.testing.allocator, io, .{ .size = 1, .queue = 2 });
    var count = Count{};
    try pool.submit(&count.task);
    pool.deinit();
    try std.testing.expectEqual(0, count.runs.load(.monotonic));
}

test "submitWait waits for room" {
    var pool = try concurrency.ThreadPool.init(std.testing.allocator, io, .{ .size = 1, .queue = 2 });
    try pool.start();
    defer pool.deinit();
    var gate: std.Io.Event = .unset;
    var blocker = Count{ .gate = &gate };
    try pool.submit(&blocker.task);
    blocker.started.waitUncancelable(io);
    var counts: [3]Count = @splat(.{});
    try pool.submit(&counts[0].task);
    try pool.submit(&counts[1].task);
    const opener = try later(&gate, 20);
    defer opener.join();
    try pool.submitWait(&counts[2].task);
}

/// Runs `inner` through `pool.run`, from inside the pool.
const Nested = struct {
    task: concurrency.Task = .{ .run = run },
    pool: *concurrency.ThreadPool,
    inner: Count = .{},
    owned: bool = false,

    fn run(task: *concurrency.Task) void {
        const self: *Nested = @fieldParentPtr("task", task);
        self.owned = self.pool.owns();
        self.pool.run(&self.inner.task);
    }
};

test "run waits for the task, and runs inline on a thread of the pool or once closed" {
    var pool = try concurrency.ThreadPool.init(std.testing.allocator, io, .{ .size = 1 });
    try pool.start();
    var nested = Nested{ .pool = &pool };
    pool.run(&nested.task);
    try std.testing.expect(nested.owned);
    try std.testing.expect(!pool.owns());
    try std.testing.expectEqual(1, nested.inner.runs.load(.monotonic));
    pool.close();
    var after = Count{};
    pool.run(&after.task);
    try std.testing.expectEqual(1, after.runs.load(.monotonic));
    pool.deinit();
}

test "run sleeps until a slow task finishes" {
    var pool = try concurrency.ThreadPool.init(std.testing.allocator, io, .{ .size = 1 });
    defer pool.deinit();
    try pool.start();
    var gate: std.Io.Event = .unset;
    var slow = Count{ .gate = &gate };
    const opener = try later(&gate, 20);
    pool.run(&slow.task);
    opener.join();
    try std.testing.expectEqual(1, slow.runs.load(.monotonic));
}

test "deinit reports the tasks it is still waiting for" {
    var pool = try concurrency.ThreadPool.init(std.testing.allocator, io, .{ .size = 1, .report_ms = 10 });
    try pool.start();
    var gate: std.Io.Event = .unset;
    var slow = Count{ .gate = &gate };
    try pool.submit(&slow.task);
    const opener = try later(&gate, 30);
    defer opener.join();
    pool.deinit();
    try std.testing.expectEqual(1, slow.runs.load(.monotonic));
}

const Flood = struct {
    pool: *concurrency.ThreadPool,
    counts: []Count,

    fn submitAll(self: *Flood) void {
        for (self.counts) |*count| self.pool.submitWait(&count.task) catch unreachable;
    }
};

test "many threads submitting at once lose nothing" {
    var pool = try concurrency.ThreadPool.init(std.testing.allocator, io, .{ .size = 4, .queue = 8 });
    try pool.start();
    const counts = try std.testing.allocator.alloc(Count, 4000);
    defer std.testing.allocator.free(counts);
    @memset(counts, .{});
    var floods: [4]Flood = undefined;
    var threads: [4]std.Thread = undefined;
    for (&floods, &threads, 0..) |*flood, *thread, n| {
        flood.* = .{ .pool = &pool, .counts = counts[n * 1000 ..][0..1000] };
        thread.* = try std.Thread.spawn(.{}, Flood.submitAll, .{flood});
    }
    for (threads) |thread| thread.join();
    pool.deinit();
    for (counts) |count| try std.testing.expectEqual(1, count.runs.load(.monotonic));
}

test "one wake-up for two tasks still runs both at once" {
    var pool = try concurrency.ThreadPool.init(std.testing.allocator, io, .{ .size = 2 });
    try pool.start();
    defer pool.deinit();
    while (pool.sleepers.load(.seq_cst) < 2) std.Io.sleep(io, .fromMilliseconds(1), .awake) catch {};
    var second = Count{};
    var first = Count{ .gate = &second.started };
    // Pushed with no wake-up of its own, as when the thread woken for it found it behind one half pushed.
    _ = pool.pending.fetchAdd(1, .seq_cst);
    try std.testing.expect(pool.queue.push(&first.task));
    try pool.submit(&second.task);
    second.started.waitUncancelable(io);
}
