const std = @import("std");
const io = std.testing.io;

const concurrency = @import("concurrency.zig");

const Counter = struct {
    runs: std.atomic.Value(u32) = .init(0),
    /// Set from inside the run, as a `stop` that lands while the job runs.
    stop_from_inside: ?*std.atomic.Value(bool) = null,
    /// Parked from inside the run, taking the reactor's last slot before the job's timer can.
    blocker: ?struct { reactor: *concurrency.Reactor, wait: *concurrency.Wait } = null,
    parked: std.Io.Event = .unset,

    fn run(context: *anyopaque) void {
        const self: *Counter = @ptrCast(@alignCast(context));
        const before = self.runs.fetchAdd(1, .monotonic);
        if (self.stop_from_inside) |flag| flag.store(true, .seq_cst);
        const blocker = self.blocker orelse return;
        if (before > 0) return;
        blocker.reactor.park(blocker.wait, null, 60_000) catch unreachable;
        self.parked.set(io);
    }
};

fn idle(_: *concurrency.Task) void {}

const Fixture = struct {
    pool: concurrency.ThreadPool,
    reactor: concurrency.Reactor,

    fn init(self: *Fixture, slots: u32) !void {
        self.pool = try concurrency.ThreadPool.init(std.testing.allocator, io, .{ .size = 2 });
        self.reactor = try concurrency.Reactor.init(std.testing.allocator, io, &self.pool, .{ .slots = slots });
        try self.pool.start();
        try self.reactor.start();
    }

    fn deinit(self: *Fixture) void {
        self.reactor.deinit();
        self.pool.deinit();
    }
};

fn sleepMs(ms: u32) void {
    std.Io.sleep(io, .fromMilliseconds(ms), .awake) catch {};
}

test "runs every interval until stopped, and never after" {
    var fixture: Fixture = undefined;
    try fixture.init(4);
    defer fixture.deinit();
    var counter = Counter{};
    var periodic = concurrency.Periodic.init(&fixture.reactor, io, 0, .{ .context = &counter, .run = Counter.run });
    try periodic.start();
    while (counter.runs.load(.monotonic) < 3) sleepMs(1);
    periodic.stop();
    const runs = counter.runs.load(.monotonic);
    sleepMs(10);
    try std.testing.expectEqual(runs, counter.runs.load(.monotonic));
}

test "a stop that comes while the job runs ends it after that run" {
    var fixture: Fixture = undefined;
    try fixture.init(4);
    defer fixture.deinit();
    var counter = Counter{};
    var periodic = concurrency.Periodic.init(&fixture.reactor, io, 1, .{ .context = &counter, .run = Counter.run });
    counter.stop_from_inside = &periodic.stopping;
    try periodic.start();
    while (periodic.holds.load(.acquire) != 0) sleepMs(1);
    periodic.stop();
    try std.testing.expectEqual(1, counter.runs.load(.monotonic));
}

test "waits for the reactor to have room for the next run, and refuses to start without room" {
    var fixture: Fixture = undefined;
    try fixture.init(1);
    defer fixture.deinit();
    var blocker = concurrency.Wait{ .task = .{ .run = idle } };
    var counter = Counter{ .blocker = .{ .reactor = &fixture.reactor, .wait = &blocker } };
    var periodic = concurrency.Periodic.init(&fixture.reactor, io, 1, .{ .context = &counter, .run = Counter.run });
    try periodic.start();
    counter.parked.waitUncancelable(io);
    sleepMs(10);
    try std.testing.expectEqual(1, counter.runs.load(.monotonic));
    try std.testing.expect(fixture.reactor.cancel(&blocker));
    while (counter.runs.load(.monotonic) < 3) sleepMs(1);
    periodic.stop();
    // A stop that comes while there is no room ends it.
    var again = Counter{ .blocker = .{ .reactor = &fixture.reactor, .wait = &blocker } };
    var stuck = concurrency.Periodic.init(&fixture.reactor, io, 1, .{ .context = &again, .run = Counter.run });
    try stuck.start();
    again.parked.waitUncancelable(io);
    sleepMs(5);
    stuck.stop();
    try std.testing.expectEqual(1, again.runs.load(.monotonic));
    var other = concurrency.Periodic.init(&fixture.reactor, io, 1, .{ .context = &counter, .run = Counter.run });
    try std.testing.expectError(error.Full, other.start());
    other.stop();
}

test "ends when the reactor closes" {
    var fixture: Fixture = undefined;
    try fixture.init(1);
    var counter = Counter{};
    var periodic = concurrency.Periodic.init(&fixture.reactor, io, 60_000, .{ .context = &counter, .run = Counter.run });
    try periodic.start();
    fixture.deinit();
    periodic.stop();
    try std.testing.expectEqual(0, counter.runs.load(.monotonic));
}
