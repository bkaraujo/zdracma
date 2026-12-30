const std = @import("std");
const io = std.testing.io;
const linux = std.os.linux;

const concurrency = @import("concurrency.zig");
const reactor_module = @import("concurrency/reactor/reactor.zig");

/// A wait that records how it ended and signals it.
const Probe = struct {
    wait: concurrency.Wait = .{ .task = .{ .run = run } },
    done: std.Io.Event = .unset,
    runs: std.atomic.Value(u32) = .init(0),

    fn run(task: *concurrency.Task) void {
        const wait: *concurrency.Wait = @fieldParentPtr("task", task);
        const self: *Probe = @fieldParentPtr("wait", wait);
        _ = self.runs.fetchAdd(1, .monotonic);
        self.done.set(io);
    }

    fn outcome(self: *Probe) concurrency.Outcome {
        self.done.waitUncancelable(io);
        return self.wait.outcome;
    }
};

/// A task that does nothing, to fill the pool's queue.
const Idle = struct {
    task: concurrency.Task = .{ .run = run },
    fn run(_: *concurrency.Task) void {}
};

const Fixture = struct {
    pool: concurrency.ThreadPool,
    reactor: concurrency.Reactor,

    fn init(self: *Fixture, pool: concurrency.ThreadPoolOptions, options: concurrency.ReactorOptions, start: bool) !void {
        self.pool = try concurrency.ThreadPool.init(std.testing.allocator, io, pool);
        self.reactor = try concurrency.Reactor.init(std.testing.allocator, io, &self.pool, options);
        if (start) {
            try self.pool.start();
            try self.reactor.start();
        }
    }

    fn deinit(self: *Fixture) void {
        self.reactor.deinit();
        self.pool.deinit();
    }
};

fn pipe() ![2]linux.fd_t {
    var fds: [2]linux.fd_t = undefined;
    if (linux.errno(linux.pipe2(&fds, .{ .CLOEXEC = true })) != .SUCCESS) return error.Pipe;
    return fds;
}

fn put(fd: linux.fd_t) void {
    _ = linux.write(fd, "x", 1);
}

fn take(fd: linux.fd_t) void {
    var byte: [1]u8 = undefined;
    _ = linux.read(fd, &byte, 1);
}

test "a timer ends with timeout, the earliest first" {
    var fixture: Fixture = undefined;
    try fixture.init(.{ .size = 2 }, .{ .slots = 4 }, true);
    defer fixture.deinit();
    var long = Probe{};
    var short = Probe{};
    try fixture.reactor.park(&long.wait, null, 60);
    try fixture.reactor.park(&short.wait, null, 5);
    try std.testing.expectEqual(.timeout, short.outcome());
    try std.testing.expect(!long.done.isSet());
    try std.testing.expectEqual(.timeout, long.outcome());
}

test "a descriptor ends with ready, again and again, and a stale event is ignored" {
    var fixture: Fixture = undefined;
    try fixture.init(.{ .size = 2 }, .{ .slots = 2 }, true);
    defer fixture.deinit();
    const fds = try pipe();
    defer for (fds) |fd| {
        _ = linux.close(fd);
    };
    for (0..3) |_| {
        var probe = Probe{};
        try fixture.reactor.park(&probe.wait, fds[0], 0);
        put(fds[1]);
        try std.testing.expectEqual(.ready, probe.outcome());
        take(fds[0]);
    }
    var timed = Probe{};
    try fixture.reactor.park(&timed.wait, fds[0], 5);
    try std.testing.expectEqual(.timeout, timed.outcome());
    put(fds[1]);
    std.Io.sleep(io, .fromMilliseconds(20), .awake) catch {};
    try std.testing.expectEqual(1, timed.runs.load(.monotonic));
}

test "a descriptor waited on for writing ends with ready when there is room" {
    var fixture: Fixture = undefined;
    try fixture.init(.{ .size = 2 }, .{ .slots = 2 }, true);
    defer fixture.deinit();
    const fds = try pipe();
    defer for (fds) |fd| {
        _ = linux.close(fd);
    };
    var probe = Probe{};
    try fixture.reactor.parkOn(&probe.wait, fds[1], .writable, 5000);
    try std.testing.expectEqual(.ready, probe.outcome());
}

test "cancel ends a wait once; deinit cancels the rest" {
    var fixture: Fixture = undefined;
    try fixture.init(.{ .size = 1 }, .{ .slots = 4 }, true);
    var first = Probe{};
    var rest = Probe{};
    try fixture.reactor.park(&first.wait, null, 0);
    try fixture.reactor.park(&rest.wait, null, 0);
    try std.testing.expectEqual(2, fixture.reactor.parked());
    try std.testing.expect(fixture.reactor.cancel(&first.wait));
    try std.testing.expect(!fixture.reactor.cancel(&first.wait));
    try std.testing.expectEqual(.canceled, first.outcome());
    fixture.deinit();
    try std.testing.expectEqual(.canceled, rest.outcome());
}

test "park refuses when full, closed or the descriptor cannot be watched" {
    var fixture: Fixture = undefined;
    try fixture.init(.{ .size = 1 }, .{ .slots = 1 }, false);
    defer fixture.deinit();
    var probe = Probe{};
    const null_device = linux.open("/dev/null", .{ .CLOEXEC = true }, 0);
    defer _ = linux.close(@intCast(null_device));
    try std.testing.expectError(error.Unwatchable, fixture.reactor.park(&probe.wait, @intCast(null_device), 0));
    fixture.reactor.closed.store(true, .seq_cst);
    try std.testing.expectError(error.Closed, fixture.reactor.park(&probe.wait, null, 0));
    fixture.reactor.closed.store(false, .seq_cst);
    try fixture.reactor.park(&probe.wait, null, 0);
    var other = Probe{};
    try std.testing.expectError(error.Full, fixture.reactor.park(&other.wait, null, 0));
    try std.testing.expectEqual(0, probe.runs.load(.monotonic));
    try fixture.pool.start();
}

test "a park that loses its slot to a cancel succeeds, and the task runs" {
    var fixture: Fixture = undefined;
    try fixture.init(.{ .size = 1 }, .{ .slots = 1 }, true);
    defer fixture.deinit();
    var probe = Probe{};
    fixture.reactor.closed.store(true, .seq_cst);
    reactor_module.lose_withdraw = true;
    try fixture.reactor.park(&probe.wait, null, 0);
    fixture.reactor.closed.store(false, .seq_cst);
    try std.testing.expectEqual(.canceled, probe.outcome());
    try std.testing.expect(!reactor_module.lose_withdraw);
}

fn startLater(pool: *concurrency.ThreadPool, ms: u32) !std.Thread {
    const Later = struct {
        fn run(target: *concurrency.ThreadPool, wait: u32) void {
            std.Io.sleep(io, .fromMilliseconds(wait), .awake) catch {};
            target.start() catch {};
        }
    };
    return std.Thread.spawn(.{}, Later.run, .{ pool, ms });
}

test "a task fired while the pool is full is submitted once there is room" {
    var fixture: Fixture = undefined;
    try fixture.init(.{ .size = 1, .queue = 2 }, .{ .slots = 2 }, false);
    defer fixture.deinit();
    var fillers: [2]Idle = @splat(.{});
    for (&fillers) |*filler| try fixture.pool.submit(&filler.task);
    try fixture.reactor.start();
    var probe = Probe{};
    try fixture.reactor.park(&probe.wait, null, 1);
    std.Io.sleep(io, .fromMilliseconds(20), .awake) catch {};
    try std.testing.expect(!probe.done.isSet());
    try fixture.pool.start();
    try std.testing.expectEqual(.timeout, probe.outcome());
}

test "a task still waiting for room when the reactor ends is submitted once there is room" {
    var fixture: Fixture = undefined;
    try fixture.init(.{ .size = 1, .queue = 2 }, .{ .slots = 1 }, false);
    var fillers: [2]Idle = @splat(.{});
    for (&fillers) |*filler| try fixture.pool.submit(&filler.task);
    try fixture.reactor.start();
    var probe = Probe{};
    try fixture.reactor.park(&probe.wait, null, 1);
    std.Io.sleep(io, .fromMilliseconds(20), .awake) catch {};
    const starter = try startLater(&fixture.pool, 20);
    fixture.reactor.deinit();
    starter.join();
    try std.testing.expectEqual(.timeout, probe.outcome());
    fixture.pool.deinit();
}

test "with the pool full and nothing draining, fired tasks wait for room" {
    var fixture: Fixture = undefined;
    try fixture.init(.{ .size = 1, .queue = 2 }, .{ .slots = 1 }, false);
    var fillers: [2]Idle = @splat(.{});
    for (&fillers) |*filler| try fixture.pool.submit(&filler.task);
    var probes: [3]Probe = @splat(.{});
    const starter = try startLater(&fixture.pool, 20);
    for (&probes) |*probe| {
        try fixture.reactor.park(&probe.wait, null, 0);
        try std.testing.expect(fixture.reactor.cancel(&probe.wait));
    }
    starter.join();
    fixture.deinit();
    for (&probes) |*probe| try std.testing.expectEqual(.canceled, probe.outcome());
}

test "with the pool closed, fired tasks run where they fire" {
    var fixture: Fixture = undefined;
    try fixture.init(.{ .size = 1, .queue = 2 }, .{ .slots = 2 }, false);
    var fillers: [2]Idle = @splat(.{});
    for (&fillers) |*filler| try fixture.pool.submit(&filler.task);
    try fixture.reactor.start();
    var held = Probe{};
    try fixture.reactor.park(&held.wait, null, 1);
    std.Io.sleep(io, .fromMilliseconds(20), .awake) catch {};
    fixture.pool.close();
    try std.testing.expectEqual(.timeout, held.outcome());
    var late = Probe{};
    try fixture.reactor.park(&late.wait, null, 0);
    try std.testing.expect(fixture.reactor.cancel(&late.wait));
    try std.testing.expectEqual(1, late.runs.load(.monotonic));
    try fixture.pool.start();
    fixture.deinit();
}

test "deadlines are rounded up to the millisecond" {
    try std.testing.expectEqual(-1, reactor_module.untilDeadline(std.math.maxInt(i64), 0));
    try std.testing.expectEqual(0, reactor_module.untilDeadline(5, 10));
    try std.testing.expectEqual(1, reactor_module.untilDeadline(1, 0));
    try std.testing.expectEqual(std.math.maxInt(i32), reactor_module.untilDeadline(std.math.maxInt(i64) - 1, 0));
}

test "init gives back what it took when memory runs out" {
    var pool = try concurrency.ThreadPool.init(std.testing.allocator, io, .{ .size = 1 });
    defer pool.deinit();
    for (0..3) |fail_index| {
        var failing = std.testing.FailingAllocator.init(std.testing.allocator, .{ .fail_index = fail_index });
        try std.testing.expectError(error.OutOfMemory, concurrency.Reactor.init(failing.allocator(), io, &pool, .{ .slots = 2 }));
    }
}

test "a reserved ticket canceled before it is armed runs its task as soon as it is armed" {
    var fixture: Fixture = undefined;
    try fixture.init(.{ .size = 1 }, .{ .slots = 2 }, true);
    defer fixture.deinit();
    const ticket = try fixture.reactor.reserve();

    const atomics = @import("concurrency/atomics.zig");
    atomics.forced_failures.store(1, .monotonic);
    try std.testing.expect(fixture.reactor.cancelTicket(ticket));
    try std.testing.expect(!fixture.reactor.cancelTicket(ticket));
    var probe = Probe{};
    try fixture.reactor.arm(ticket, &probe.wait, .{ .timeout_ms = 60_000 });
    try std.testing.expectEqual(.canceled, probe.outcome());
    try std.testing.expectEqual(0, fixture.reactor.parked());
}

test "a reserved ticket, once armed, is canceled by its ticket; an older one changes nothing" {
    var fixture: Fixture = undefined;
    try fixture.init(.{ .size = 1 }, .{ .slots = 1 }, true);
    defer fixture.deinit();
    const ticket = try fixture.reactor.reserve();
    var probe = Probe{};
    try fixture.reactor.arm(ticket, &probe.wait, .{});
    try std.testing.expectEqual(1, fixture.reactor.parked());
    try std.testing.expect(fixture.reactor.cancelTicket(ticket));
    try std.testing.expectEqual(.canceled, probe.outcome());
    const next = try fixture.reactor.reserve();
    try std.testing.expect(!fixture.reactor.cancelTicket(ticket));
    var other = Probe{};
    try fixture.reactor.arm(next, &other.wait, .{ .timeout_ms = 5 });
    try std.testing.expectEqual(.timeout, other.outcome());
}

/// Between the registration of a descriptor and the arming of its slot: the descriptor becomes ready, and the reactor sees it.
const Hasty = struct {
    reactor: *concurrency.Reactor,
    fd: linux.fd_t,

    fn run(context: *anyopaque) void {
        const self: *Hasty = @ptrCast(@alignCast(context));

        const atomics = @import("concurrency/atomics.zig");
        atomics.forced_failures.store(1, .monotonic);
        const state = &self.reactor.slots[0].state;
        const reserved = state.load(.seq_cst);
        put(self.fd);
        while (state.load(.seq_cst) == reserved) std.Io.sleep(io, .fromMilliseconds(1), .awake) catch {};
    }
};

test "a descriptor ready before its slot is armed ends the wait with ready" {
    var fixture: Fixture = undefined;
    try fixture.init(.{ .size = 1 }, .{ .slots = 1 }, true);
    defer fixture.deinit();
    const fds = try pipe();
    defer for (fds) |fd| {
        _ = linux.close(fd);
    };
    var hasty = Hasty{ .reactor = &fixture.reactor, .fd = fds[1] };
    reactor_module.before_armed = .{ .context = &hasty, .call = Hasty.run };
    var probe = Probe{};
    try fixture.reactor.park(&probe.wait, fds[0], 60_000);
    try std.testing.expectEqual(.ready, probe.outcome());
    try std.testing.expectEqual(0, fixture.reactor.parked());
}

test "a task postponed once the reactor looked for the last time still runs" {
    var fixture: Fixture = undefined;
    try fixture.init(.{ .size = 1, .queue = 2 }, .{ .slots = 1 }, false);
    var probe = Probe{};
    try fixture.reactor.park(&probe.wait, null, 0);
    var fillers: [2]Idle = @splat(.{});
    for (&fillers) |*filler| try fixture.pool.submit(&filler.task);
    fixture.reactor.closed.store(true, .seq_cst);
    const starter = try startLater(&fixture.pool, 20);
    try std.testing.expect(fixture.reactor.cancel(&probe.wait));
    starter.join();
    try std.testing.expectEqual(.canceled, probe.outcome());
    fixture.deinit();
}
