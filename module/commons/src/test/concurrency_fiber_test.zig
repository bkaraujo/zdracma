const std = @import("std");
const io = std.testing.io;
const linux = std.os.linux;

const concurrency = @import("concurrency.zig");

const Fixture = struct {
    pool: concurrency.ThreadPool,
    reactor: concurrency.Reactor,

    fn init(self: *Fixture, threads: u16, slots: u32) !void {
        self.pool = try concurrency.ThreadPool.init(std.testing.allocator, io, .{ .size = threads });
        self.reactor = try concurrency.Reactor.init(std.testing.allocator, io, &self.pool, .{ .slots = slots });
        try self.pool.start();
        try self.reactor.start();
    }

    fn deinit(self: *Fixture) void {
        self.reactor.deinit();
        self.pool.deinit();
    }
};

/// A fiber that waits `rounds` times (on `fd` for `interest`, or for `timeout_ms` alone when there is no `fd`) and
/// records how.
const Probe = struct {
    fiber: concurrency.Fiber = undefined,
    pool: *const concurrency.ThreadPool = undefined,
    fd: ?linux.fd_t = null,
    interest: concurrency.Interest = .readable,
    timeout_ms: u32 = 0,
    rounds: u32 = 1,
    /// Another fiber this one runs first, on its own thread.
    inner: ?*Probe = null,
    /// Takes the slot of its park first, and keeps the ticket here for the test to cancel.
    holds: bool = false,
    ticket: std.atomic.Value(u64) = .init(0),
    outcome: ?concurrency.Outcome = null,
    failure: ?concurrency.ParkError = null,
    inside: bool = false,
    on_pool: bool = false,
    done: std.Io.Event = .unset,

    fn init(self: *Probe, fixture: *Fixture) !void {
        self.pool = &fixture.pool;
        try self.fiber.init(&fixture.reactor, .{ .body = body, .finished = finished }, .{ .stack_kb = 64 });
    }

    fn body(fiber: *concurrency.Fiber) void {
        const self: *Probe = @fieldParentPtr("fiber", fiber);
        self.inside = concurrency.currentFiber() == fiber;
        if (self.inner) |inner| inner.fiber.run();
        for (0..self.rounds) |_| {
            if (self.holds) self.ticket.store(fiber.hold() catch unreachable, .release);
            self.outcome = self.wait(fiber) catch |err| {
                self.failure = err;
                return;
            };
            if (self.interest == .readable) if (self.fd) |fd| take(fd);
        }
        self.on_pool = self.pool.owns();
    }

    fn wait(self: *Probe, fiber: *concurrency.Fiber) concurrency.ParkError!concurrency.Outcome {
        const fd = self.fd orelse return fiber.park(null, .readable, self.timeout_ms);
        return switch (self.interest) {
            .readable => concurrency.readable(fd, self.timeout_ms),
            .writable => concurrency.writable(fd, self.timeout_ms),
        };
    }

    fn finished(fiber: *concurrency.Fiber) void {
        const self: *Probe = @fieldParentPtr("fiber", fiber);
        self.done.set(io);
    }

    fn finish(self: *Probe) void {
        self.done.waitUncancelable(io);
        self.fiber.deinit();
    }
};

/// A reactor wait that does nothing when it ends, to take a slot.
const Holder = struct {
    wait: concurrency.Wait = .{ .task = .{ .run = run } },
    fn run(_: *concurrency.Task) void {}
};

fn pipe() ![2]linux.fd_t {
    var fds: [2]linux.fd_t = undefined;
    if (linux.errno(linux.pipe2(&fds, .{ .CLOEXEC = true })) != .SUCCESS) return error.Pipe;
    return fds;
}

fn closeBoth(fds: [2]linux.fd_t) void {
    for (fds) |fd| _ = linux.close(fd);
}

fn put(fd: linux.fd_t) void {
    _ = linux.write(fd, "x", 1);
}

fn take(fd: linux.fd_t) void {
    var byte: [1]u8 = undefined;
    _ = linux.read(fd, &byte, 1);
}

test "a fiber that waits for nothing runs to its end on the thread that runs it" {
    var fixture: Fixture = undefined;
    try fixture.init(1, 2);
    defer fixture.deinit();
    var probe = Probe{ .rounds = 0 };
    try probe.init(&fixture);
    probe.fiber.run();
    try std.testing.expect(probe.done.isSet());
    try std.testing.expect(probe.inside);
    try std.testing.expect(!probe.on_pool);
    try std.testing.expectEqual(null, concurrency.currentFiber());
    probe.finish();
}

test "a fiber parked on a descriptor gives its thread back and comes back on the pool once it is ready" {
    var fixture: Fixture = undefined;
    try fixture.init(2, 4);
    defer fixture.deinit();
    const fds = try pipe();
    defer closeBoth(fds);
    var probe = Probe{ .fd = fds[0], .timeout_ms = 5000 };
    try probe.init(&fixture);
    probe.fiber.run();
    try std.testing.expect(!probe.done.isSet());
    try std.testing.expectEqual(null, concurrency.currentFiber());
    put(fds[1]);
    probe.finish();
    try std.testing.expectEqual(.ready, probe.outcome);
    try std.testing.expect(probe.on_pool);
}

test "a fiber parked on time alone comes back when it runs out" {
    var fixture: Fixture = undefined;
    try fixture.init(1, 2);
    defer fixture.deinit();
    var probe = Probe{ .timeout_ms = 10 };
    try probe.init(&fixture);
    try probe.fiber.start();
    probe.finish();
    try std.testing.expectEqual(.timeout, probe.outcome);
}

test "a fiber waits for room to write" {
    var fixture: Fixture = undefined;
    try fixture.init(1, 2);
    defer fixture.deinit();
    const fds = try pipe();
    defer closeBoth(fds);
    var probe = Probe{ .fd = fds[1], .interest = .writable, .timeout_ms = 5000 };
    try probe.init(&fixture);
    try probe.fiber.start();
    probe.finish();
    try std.testing.expectEqual(.ready, probe.outcome);
}

test "a park the reactor refuses comes back to the fiber as its error" {
    var fixture: Fixture = undefined;
    try fixture.init(1, 1);
    defer fixture.deinit();
    var holder = Holder{};
    try fixture.reactor.park(&holder.wait, null, 0);
    var probe = Probe{ .timeout_ms = 10 };
    try probe.init(&fixture);
    probe.fiber.run();
    probe.finish();
    try std.testing.expectEqual(@as(?concurrency.ParkError, error.Full), probe.failure);
    try std.testing.expect(fixture.reactor.cancel(&holder.wait));
}

test "outside a fiber, readable and writable poll" {
    const fds = try pipe();
    defer closeBoth(fds);
    try std.testing.expectEqual(.timeout, try concurrency.readable(fds[0], 10));
    put(fds[1]);
    try std.testing.expectEqual(.ready, try concurrency.readable(fds[0], 0));
    try std.testing.expectEqual(.ready, try concurrency.writable(fds[1], 1000));
}

test "a fiber runs another one inline, and each goes its own way" {
    var fixture: Fixture = undefined;
    try fixture.init(2, 4);
    defer fixture.deinit();
    const fds = try pipe();
    defer closeBoth(fds);
    var inner = Probe{ .fd = fds[0], .timeout_ms = 5000 };
    try inner.init(&fixture);
    var outer = Probe{ .rounds = 0, .inner = &inner };
    try outer.init(&fixture);
    outer.fiber.run();
    try std.testing.expect(outer.done.isSet());
    try std.testing.expect(!inner.done.isSet());
    put(fds[1]);
    inner.finish();
    outer.finish();
    try std.testing.expectEqual(.ready, inner.outcome);
    try std.testing.expect(inner.inside);
}

test "many fibers wait and wake again and again across the pool's threads" {
    const count = 64;
    const rounds = 3;
    var fixture: Fixture = undefined;
    try fixture.init(4, count);
    defer fixture.deinit();
    var pipes: [count][2]linux.fd_t = undefined;
    var probes: [count]Probe = undefined;
    for (&probes, &pipes) |*probe, *fds| {
        fds.* = try pipe();
        probe.* = .{ .fd = fds[0], .timeout_ms = 5000, .rounds = rounds };
        try probe.init(&fixture);
        try probe.fiber.start();
    }
    for (pipes) |fds| {
        for (0..rounds) |_| put(fds[1]);
    }
    for (&probes, pipes) |*probe, fds| {
        probe.finish();
        closeBoth(fds);
        try std.testing.expectEqual(.ready, probe.outcome);
        try std.testing.expect(probe.on_pool);
    }
}

test "a park the reactor cannot watch comes back to the fiber as its error" {
    var fixture: Fixture = undefined;
    try fixture.init(1, 2);
    defer fixture.deinit();
    const null_device = linux.open("/dev/null", .{ .CLOEXEC = true }, 0);
    defer _ = linux.close(@intCast(null_device));
    var probe = Probe{ .fd = @intCast(null_device), .timeout_ms = 10 };
    try probe.init(&fixture);
    probe.fiber.run();
    probe.finish();
    try std.testing.expectEqual(@as(?concurrency.ParkError, error.Unwatchable), probe.failure);
}

test "a park held ahead ends when its ticket is canceled, before or after it parks" {
    var fixture: Fixture = undefined;
    try fixture.init(1, 2);
    defer fixture.deinit();
    var probe = Probe{ .holds = true, .rounds = 2 };
    try probe.init(&fixture);
    probe.fiber.run();
    // Read before the cancel: right after it the second round may already have put its own ticket there.
    const first = probe.ticket.load(.acquire);
    try std.testing.expect(fixture.reactor.cancelTicket(first));
    // The second round holds again; cancel it as soon as it is there, parked or not.
    while (probe.ticket.load(.acquire) == first) std.Io.sleep(io, .fromMilliseconds(1), .awake) catch {};
    _ = fixture.reactor.cancelTicket(probe.ticket.load(.acquire));
    probe.finish();
    try std.testing.expectEqual(.canceled, probe.outcome);
}
