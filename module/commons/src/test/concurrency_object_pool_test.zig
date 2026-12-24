const std = @import("std");
const io = std.testing.io;

const fiber_module = @import("concurrency/fiber.zig");
const object_pool = @import("concurrency/object_pool.zig");
const reactor_module = @import("concurrency/reactor.zig");
const thread_pool = @import("concurrency/thread_pool.zig");

/// What the pool lends in these tests: a number the factory counts.
const Item = struct { id: u32 };
const Pool = object_pool.ObjectPool(Item);

/// A factory that counts what the pool does and can be told to fail.
const Fake = struct {
    items: [16]Item = undefined,
    opened: u32 = 0,
    closed: u32 = 0,
    fail_open: bool = false,
    /// What failed to open did so for want of room.
    crowded: bool = false,
    /// A lease to give back from inside `create`, once.
    give_back: ?struct { pool: *Pool, lease: Pool.Lease } = null,
    healthy: bool = true,
    sound: bool = true,
    /// A pool to borrow from inside `create` and `destroy`, once: what it lent.
    borrow: ?*Pool = null,
    borrowed: ?Pool.Lease = null,
    /// A pool to call `maintain` on from inside `create`, once.
    reenter: ?*Pool = null,

    fn factory(self: *Fake) object_pool.Factory(Item) {
        return .{ .context = self, .create = &create, .destroy = &destroy, .valid = &valid, .sound = &isSound, .crowded = &isCrowded, .noun = "item" };
    }

    fn from(context: *anyopaque) *Fake {
        return @ptrCast(@alignCast(context));
    }

    fn create(context: *anyopaque) ?*Item {
        const self = from(context);
        if (self.reenter) |pool| {
            self.reenter = null;
            pool.maintain();
        }
        self.meddle();
        if (self.give_back) |back| {
            self.give_back = null;
            back.pool.release(back.lease);
        }
        if (self.fail_open) return null;
        const item = &self.items[self.opened % self.items.len];
        self.opened += 1;
        item.id = self.opened;
        return item;
    }

    fn destroy(context: *anyopaque, _: *Item) void {
        const self = from(context);
        self.meddle();
        self.closed += 1;
    }

    fn meddle(self: *Fake) void {
        const pool = self.borrow orelse return;
        self.borrow = null;
        self.borrowed = pool.tryAcquire() catch null;
    }

    fn isSound(context: *anyopaque, _: *Item) bool {
        return from(context).sound;
    }

    fn isCrowded(context: *anyopaque) bool {
        return from(context).crowded;
    }

    fn valid(context: *anyopaque, _: *Item) bool {
        return from(context).healthy;
    }
};

fn sleepMs(ms: u32) void {
    std.Io.sleep(io, .fromMilliseconds(ms), .awake) catch {};
}

fn init(fake: *Fake, settings: object_pool.Settings) !Pool {
    return Pool.init(std.testing.allocator, io, "test", fake.factory(), settings);
}

test "reuses an object given back" {
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 2 });
    defer p.deinit();
    const first = try p.acquire();
    p.release(first);
    const second = try p.acquire();
    try std.testing.expectEqual(first.object, second.object);
    try std.testing.expectEqual(1, fake.opened);
    try std.testing.expectEqual(1, p.size());
    p.release(second);
    try std.testing.expectEqual(1, p.idleCount());
}

test "times out when every object is lent, and tryAcquire does not wait" {
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 1, .acquire_timeout_ms = 20 });
    defer p.deinit();
    const held = try p.acquire();
    try std.testing.expectError(error.Timeout, p.acquire());
    try std.testing.expectEqual(null, try p.tryAcquire());
    p.release(held);
}

test "a waiting acquire gets the object that comes back" {
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 1, .acquire_timeout_ms = 5000 });
    defer p.deinit();
    const held = try p.acquire();
    const Waiter = struct {
        fn run(target: *Pool, out: *?Pool.Lease) void {
            out.* = target.acquire() catch null;
        }
    };
    var got: ?Pool.Lease = null;
    const thread = try std.Thread.spawn(.{}, Waiter.run, .{ &p, &got });
    sleepMs(30);
    p.release(held);
    thread.join();
    try std.testing.expectEqual(held.object, got.?.object);
    p.release(got.?);
}

test "a create that fails gives the place back" {
    var fake = Fake{ .fail_open = true };
    var p = try init(&fake, .{ .max_size = 1 });
    defer p.deinit();
    try std.testing.expectError(error.CreateFailed, p.acquire());
    try std.testing.expectEqual(0, p.size());
    fake.fail_open = false;
    p.release(try p.acquire());
}

test "with no room for one more object, an acquire waits for one of those lent" {
    var fake = Fake{ .crowded = true };
    var p = try init(&fake, .{ .max_size = 3, .acquire_timeout_ms = 5000 });
    defer p.deinit();
    const held = try p.acquire();
    fake.fail_open = true;
    const Later = struct {
        fn run(pool: *Pool, lease: Pool.Lease) void {
            sleepMs(30);
            pool.release(lease);
        }
    };
    const thread = try std.Thread.spawn(.{}, Later.run, .{ &p, held });
    const got = try p.acquire();
    thread.join();
    try std.testing.expectEqual(held.object, got.object);
    // One that comes back while the maker refuses is taken at once.
    fake.give_back = .{ .pool = &p, .lease = got };
    const again = try p.acquire();
    try std.testing.expectEqual(held.object, again.object);
    try std.testing.expectEqual(1, fake.opened);
    // With none to wait for, it fails.
    p.discard(again);
    try std.testing.expectError(error.CreateFailed, p.acquire());
}

test "with no room for one more object, an acquire tries to make one again now and then" {
    var fake = Fake{ .crowded = true };
    var p = try init(&fake, .{ .max_size = 2, .acquire_timeout_ms = 5000 });
    defer p.deinit();
    const held = try p.acquire();
    defer p.release(held);
    fake.fail_open = true;
    const Later = struct {
        fn run(flag: *bool) void {
            sleepMs(30);
            @atomicStore(bool, flag, false, .seq_cst);
        }
    };
    const thread = try std.Thread.spawn(.{}, Later.run, .{&fake.fail_open});
    const got = try p.acquire();
    thread.join();
    try std.testing.expect(got.object != held.object);
    p.release(got);
}

test "discard closes the object and frees its place" {
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 1 });
    defer p.deinit();
    p.discard(try p.acquire());
    try std.testing.expectEqual(1, fake.closed);
    try std.testing.expectEqual(0, p.size());
    p.release(try p.acquire());
    try std.testing.expectEqual(2, fake.opened);
}

test "an invalid idle object is replaced; validation can be off" {
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 1 });
    defer p.deinit();
    p.release(try p.acquire());
    fake.healthy = false;
    p.release(try p.acquire());
    try std.testing.expectEqual(2, fake.opened);
    try std.testing.expectEqual(1, fake.closed);
    p.settings.validate_on_acquire = false;
    p.release(try p.acquire());
    try std.testing.expectEqual(2, fake.opened);
}

test "objects past their lifetime or idle timeout are not lent" {
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 1, .idle_timeout_ms = 10, .max_lifetime_ms = 0 });
    defer p.deinit();
    p.release(try p.acquire());
    sleepMs(30);
    p.release(try p.acquire());
    try std.testing.expectEqual(2, fake.opened);
    p.settings.idle_timeout_ms = 0;
    p.settings.max_lifetime_ms = 10;
    sleepMs(30);
    p.release(try p.acquire());
    try std.testing.expectEqual(3, fake.opened);
    try std.testing.expectEqual(2, fake.closed);
}

test "maintain ages out idle objects past min_idle, keeps the young ones and refills min_idle" {
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 3, .min_idle = 2, .idle_timeout_ms = 20, .max_lifetime_ms = 0 });
    defer p.deinit();
    p.maintain();
    try std.testing.expectEqual(2, p.idleCount());
    const leases = [_]Pool.Lease{ try p.acquire(), try p.acquire(), try p.acquire() };
    for (leases) |lease| p.release(lease);
    sleepMs(40);
    p.maintain();
    try std.testing.expectEqual(2, p.idleCount());
    try std.testing.expectEqual(3, fake.opened);
    try std.testing.expectEqual(1, fake.closed);
    p.settings.max_lifetime_ms = 10;
    p.maintain();
    try std.testing.expectEqual(2, p.idleCount());
    try std.testing.expectEqual(5, fake.opened);
    try std.testing.expectEqual(3, fake.closed);
    p.maintain();
    try std.testing.expectEqual(5, fake.opened);
}

test "an idle object kept for min_idle is still lent after the idle timeout" {
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 1, .min_idle = 1, .idle_timeout_ms = 10, .max_lifetime_ms = 0 });
    defer p.deinit();
    p.release(try p.acquire());
    sleepMs(30);
    p.release(try p.acquire());
    try std.testing.expectEqual(1, fake.opened);
}

test "maintain stops when the factory fails, when the pool is full and when it already runs" {
    var fake = Fake{ .fail_open = true };
    var p = try init(&fake, .{ .min_idle = 2, .max_size = 2 });
    defer p.deinit();
    p.maintain();
    try std.testing.expectEqual(0, p.size());
    fake.fail_open = false;
    const held = [_]Pool.Lease{ try p.acquire(), try p.acquire() };
    p.maintain();
    for (held) |lease| p.release(lease);
    p.discard(try p.acquire());
    fake.reenter = &p;
    p.maintain();
    try std.testing.expectEqual(2, p.idleCount());
}

test "an object that is not sound when it comes back is closed, whatever the validation" {
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 1, .validate_on_acquire = false });
    defer p.deinit();
    const lease = try p.acquire();
    fake.sound = false;
    p.release(lease);
    try std.testing.expectEqual(1, fake.closed);
    try std.testing.expectEqual(0, p.size());
    fake.sound = true;
    p.release(try p.acquire());
    try std.testing.expectEqual(2, fake.opened);
}

test "while maintain closes one object, the others are lent; its place serves again" {
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 2, .idle_timeout_ms = 30, .max_lifetime_ms = 0 });
    defer p.deinit();
    const leases = [_]Pool.Lease{ try p.acquire(), try p.acquire() };
    p.release(leases[0]);
    sleepMs(40);
    p.release(leases[1]);
    fake.borrow = &p;
    p.maintain();
    try std.testing.expectEqual(1, fake.closed);
    try std.testing.expectEqual(leases[1].object, fake.borrowed.?.object);
    try std.testing.expectEqual(0, p.idleCount());
    const again = try p.acquire();
    try std.testing.expectEqual(3, fake.opened);
    p.release(again);
    p.release(fake.borrowed.?);
    try std.testing.expectEqual(2, p.idleCount());
}

test "a place popped while maintain has it goes back to where it belongs" {
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 1, .idle_timeout_ms = 10, .max_lifetime_ms = 0 });
    defer p.deinit();
    p.release(try p.acquire());
    sleepMs(30);
    // As the object is closed: nothing to lend, and the place is free after.
    fake.borrow = &p;
    p.maintain();
    try std.testing.expectEqual(null, fake.borrowed);
    try std.testing.expectEqual(1, fake.closed);
    p.release(try p.acquire());
    sleepMs(30);
    // As another is made in a place left hollow: the new object is idle after.
    p.maintain();
    try std.testing.expectEqual(0, p.size());
    p.settings.min_idle = 1;
    fake.borrow = &p;
    p.maintain();
    try std.testing.expectEqual(null, fake.borrowed);
    try std.testing.expectEqual(1, p.idleCount());
    p.release(try p.acquire());
    try std.testing.expectEqual(3, fake.opened);
}

test "a place left hollow stays so when no object can be made for it" {
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 1, .idle_timeout_ms = 10, .max_lifetime_ms = 0 });
    defer p.deinit();
    p.release(try p.acquire());
    sleepMs(30);

    const atomics = @import("concurrency/atomics.zig");
    atomics.forced_failures.store(1, .monotonic);
    p.maintain();
    p.settings.min_idle = 1;
    fake.fail_open = true;
    p.maintain();
    try std.testing.expectEqual(0, p.size());
    fake.fail_open = false;
    p.release(try p.acquire());
    try std.testing.expectEqual(1, p.idleCount());
}

test "maintain leaves alone an object borrowed, or replaced, since it looked" {
    const Other = struct {
        pool: *Pool,
        keep: bool,
        lease: ?Pool.Lease = null,

        fn call(context: *anyopaque) void {
            const self: *@This() = @ptrCast(@alignCast(context));
            const lease = self.pool.acquire() catch return;
            if (self.keep) self.lease = lease else self.pool.release(lease);
        }
    };
    defer object_pool.before_hold = null;
    for ([_]bool{ true, false }) |keep| {
        var fake = Fake{};
        var p = try init(&fake, .{ .max_size = 1, .idle_timeout_ms = 200, .max_lifetime_ms = 0 });
        defer p.deinit();
        p.release(try p.acquire());
        sleepMs(210);
        var other: Other = .{ .pool = &p, .keep = keep };
        object_pool.before_hold = .{ .context = &other, .call = Other.call };
        p.maintain();
        // Only the borrower closed it, past its timeout, and made another.
        try std.testing.expectEqual(1, fake.closed);
        try std.testing.expectEqual(2, fake.opened);
        try std.testing.expectEqual(1, p.size());
        if (other.lease) |lease| p.release(lease);
        try std.testing.expectEqual(1, p.idleCount());
    }
}

test "close refuses borrowers and closes what comes back" {
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 2 });
    defer p.deinit();
    const lent = try p.acquire();
    p.release(try p.acquire());
    p.close();
    p.close();
    try std.testing.expectEqual(1, fake.closed);
    try std.testing.expectError(error.Closed, p.acquire());
    try std.testing.expectError(error.Closed, p.tryAcquire());
    p.release(lent);
    try std.testing.expectEqual(2, fake.closed);
    try std.testing.expectEqual(0, p.size());
    p.maintain();
    try std.testing.expectEqual(0, p.size());
}

test "maintain closes what it puts back into a closed pool" {
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 2 });
    defer p.deinit();
    p.release(try p.acquire());
    p.closed.store(true, .seq_cst);
    p.maintain();
    try std.testing.expectEqual(1, fake.closed);
}

test "settings are normalized when the pool is made" {
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 0, .min_idle = 5, .maintenance_interval_ms = 0 });
    defer p.deinit();
    try std.testing.expectEqual(1, p.settings.max_size);
    try std.testing.expectEqual(1, p.settings.min_idle);
    try std.testing.expectEqual(1, p.settings.maintenance_interval_ms);
}

test "an object lent for too long is reported once" {
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 2, .lease_timeout_ms = 10 });
    defer p.deinit();
    const slow = try p.acquire();
    try std.testing.expectEqual(0, p.checkLeases());
    sleepMs(30);
    const fresh = try p.acquire();
    try std.testing.expectEqual(1, p.checkLeases());
    try std.testing.expectEqual(0, p.checkLeases());
    p.release(slow);
    p.release(fresh);
    p.settings.lease_timeout_ms = 0;
    const unlimited = try p.acquire();
    sleepMs(30);
    try std.testing.expectEqual(0, p.checkLeases());
    p.release(unlimited);
}

test "stats: the size, what is idle and lent, the waits given up and the objects lent for too long" {
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 2, .acquire_timeout_ms = 5, .lease_timeout_ms = 10 });
    defer p.deinit();
    try std.testing.expectEqual(Pool.Stats{ .max = 2, .idle = 0, .lent = 0, .waiting = 0, .timeouts = 0, .stuck = 0 }, p.stats());
    const first = try p.acquire();
    const second = try p.acquire();
    try std.testing.expectError(error.Timeout, p.acquire());
    p.release(second);
    sleepMs(30);
    const stats = p.stats();
    try std.testing.expectEqual(Pool.Stats{ .max = 2, .idle = 1, .lent = 1, .waiting = 0, .timeouts = 1, .stuck = 1 }, stats);
    p.release(first);
}

test "init gives back what it took when memory runs out" {
    var fake = Fake{};
    for (0..2) |fail_index| {
        var failing = std.testing.FailingAllocator.init(std.testing.allocator, .{ .fail_index = fail_index });
        try std.testing.expectError(error.OutOfMemory, Pool.init(failing.allocator(), io, "test", fake.factory(), .{}));
    }
}

test "the stacks retry a swap they lost" {
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 2 });
    defer p.deinit();

    const atomics = @import("concurrency/atomics.zig");
    atomics.forced_failures.store(2, .monotonic);
    const lease = try p.acquire();
    atomics.forced_failures.store(1, .monotonic);
    p.release(lease);
    try std.testing.expectEqual(0, atomics.forced_failures.load(.monotonic));
    try std.testing.expectEqual(1, p.idleCount());
}

/// Borrows and gives back, many times, from its own thread.
const Borrower = struct {
    pool: *Pool,
    errors: std.atomic.Value(u32) = .init(0),

    /// Closes and makes objects all along, under the borrowers.
    fn upkeep(target: *Pool, over: *const std.atomic.Value(bool)) void {
        while (!over.load(.acquire)) target.maintain();
    }

    fn run(self: *Borrower) void {
        for (0..2000) |n| {
            const lease = self.pool.acquire() catch {
                _ = self.errors.fetchAdd(1, .monotonic);
                continue;
            };
            if (n % 7 == 0) self.pool.discard(lease) else self.pool.release(lease);
        }
    }
};

test "many borrowers at once never get the same object twice" {
    const Exclusive = struct {
        items: [4]Item = undefined,
        used: [4]std.atomic.Value(bool) = @splat(.init(false)),
        next: std.atomic.Value(u32) = .init(0),

        fn factory(self: *@This()) object_pool.Factory(Item) {
            return .{ .context = self, .create = &create, .destroy = &destroy, .valid = &valid };
        }
        fn create(context: *anyopaque) ?*Item {
            const self: *@This() = @ptrCast(@alignCast(context));
            for (&self.items, &self.used) |*item, *used| {
                if (!used.swap(true, .acq_rel)) return item;
            }
            return null;
        }
        fn destroy(context: *anyopaque, item: *Item) void {
            const self: *@This() = @ptrCast(@alignCast(context));
            const index = (@intFromPtr(item) - @intFromPtr(&self.items)) / @sizeOf(Item);
            self.used[index].store(false, .release);
        }
        fn valid(_: *anyopaque, _: *Item) bool {
            return true;
        }
    };
    var exclusive = Exclusive{};
    var p = try Pool.init(std.testing.allocator, io, "stress", exclusive.factory(), .{
        .max_size = 4,
        .min_idle = 2,
        .acquire_timeout_ms = 10_000,
    });
    defer p.deinit();
    var borrowers: [8]Borrower = @splat(.{ .pool = &p });
    var threads: [8]std.Thread = undefined;
    // Past their lifetime at once: `maintain` never stops closing what is idle.
    p.settings.max_lifetime_ms = 1;
    var over: std.atomic.Value(bool) = .init(false);
    const upkeep = try std.Thread.spawn(.{}, Borrower.upkeep, .{ &p, &over });
    for (&borrowers, &threads) |*borrower, *thread| thread.* = try std.Thread.spawn(.{}, Borrower.run, .{borrower});
    for (threads) |thread| thread.join();
    over.store(true, .release);
    upkeep.join();
    for (borrowers) |borrower| try std.testing.expectEqual(0, borrower.errors.load(.monotonic));
    try std.testing.expect(p.size() <= 4);
    // No place was lost: all four can be lent at once.
    p.settings.max_lifetime_ms = 0;
    var leases: [4]Pool.Lease = undefined;
    for (&leases) |*lease| lease.* = (try p.tryAcquire()).?;
    for (leases) |lease| p.release(lease);
}

/// Pools whose borrowers are fibers, on one thread and a reactor.
const Fibers = struct {
    threads: thread_pool.ThreadPool,
    reactor: reactor_module.Reactor,

    fn init(self: *Fibers, slots: u32) !void {
        self.threads = try thread_pool.ThreadPool.init(std.testing.allocator, io, .{ .size = 1 });
        self.reactor = try reactor_module.Reactor.init(std.testing.allocator, io, &self.threads, .{ .slots = slots });
        try self.threads.start();
        try self.reactor.start();
    }

    fn deinit(self: *Fibers) void {
        self.reactor.deinit();
        self.threads.deinit();
    }
};

/// A fiber that borrows from `pool`, keeps the object until `hold` is readable (if given), and gives it back.
const FiberBorrower = struct {
    fiber: fiber_module.Fiber = undefined,
    pool: *Pool,
    hold: ?std.os.linux.fd_t = null,
    got: bool = false,
    failure: ?object_pool.Error = null,
    done: std.Io.Event = .unset,

    fn start(self: *FiberBorrower, fibers: *Fibers) !void {
        try self.fiber.init(&fibers.reactor, .{ .body = body, .finished = finished }, .{ .stack_kb = 64 });
        self.fiber.run();
    }

    fn body(fiber: *fiber_module.Fiber) void {
        const self: *FiberBorrower = @fieldParentPtr("fiber", fiber);
        const lease = self.pool.acquire() catch |err| {
            self.failure = err;
            return;
        };
        self.got = true;
        if (self.hold) |fd| _ = fiber_module.readable(fd, 5000) catch {};
        self.pool.release(lease);
    }

    fn finished(fiber: *fiber_module.Fiber) void {
        const self: *FiberBorrower = @fieldParentPtr("fiber", fiber);
        self.done.set(io);
    }

    fn finish(self: *FiberBorrower) void {
        self.done.waitUncancelable(io);
        self.fiber.deinit();
    }
};

fn pipe() ![2]std.os.linux.fd_t {
    var fds: [2]std.os.linux.fd_t = undefined;
    if (std.os.linux.errno(std.os.linux.pipe2(&fds, .{ .CLOEXEC = true })) != .SUCCESS) return error.Pipe;
    return fds;
}

fn closeBoth(fds: [2]std.os.linux.fd_t) void {
    for (fds) |fd| _ = std.os.linux.close(fd);
}

test "a fiber waiting for an object parks, leaving its thread free, and gets the object once it comes back" {
    var fibers: Fibers = undefined;
    try fibers.init(8);
    defer fibers.deinit();
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 1, .acquire_timeout_ms = 5000 });
    defer p.deinit();
    const fds = try pipe();
    defer closeBoth(fds);
    var holder = FiberBorrower{ .pool = &p, .hold = fds[0] };
    try holder.start(&fibers);
    var waiter = FiberBorrower{ .pool = &p };
    try waiter.start(&fibers);
    try std.testing.expect(!waiter.got);
    _ = std.os.linux.write(fds[1], "x", 1);
    holder.finish();
    waiter.finish();
    try std.testing.expect(waiter.got);
}

test "a fiber that gave up waiting is skipped; one whose epoch moved does not park; closing wakes the rest" {
    var fibers: Fibers = undefined;
    try fibers.init(8);
    defer fibers.deinit();
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 1, .acquire_timeout_ms = 5000 });
    defer p.deinit();
    const fds = try pipe();
    defer closeBoth(fds);
    var holder = FiberBorrower{ .pool = &p, .hold = fds[0] };
    try holder.start(&fibers);
    p.settings.acquire_timeout_ms = 20;
    var quitter = FiberBorrower{ .pool = &p };
    try quitter.start(&fibers);
    quitter.finish();
    try std.testing.expectEqual(error.Timeout, quitter.failure.?);
    p.settings.acquire_timeout_ms = 5000;
    object_pool.slip_epoch = true;
    var waiter = FiberBorrower{ .pool = &p };
    try waiter.start(&fibers);
    try std.testing.expect(!object_pool.slip_epoch);
    var late = FiberBorrower{ .pool = &p };
    try late.start(&fibers);
    _ = std.os.linux.write(fds[1], "x", 1);
    holder.finish();
    waiter.finish();
    try std.testing.expect(waiter.got);
    late.finish();
    try std.testing.expect(late.got);
}

test "a fiber waits by looking again when the queue is full, and on the futex when the reactor will not park it" {
    var fibers: Fibers = undefined;
    try fibers.init(2);
    defer fibers.deinit();
    var fake = Fake{};
    var p = try init(&fake, .{ .max_size = 1, .acquire_timeout_ms = 20 });
    defer p.deinit();
    const held = try p.acquire();
    while (p.sleepers.push(.{ .reactor = &fibers.reactor, .ticket = 0 })) {}
    var napper = FiberBorrower{ .pool = &p };
    try napper.start(&fibers);
    napper.finish();
    try std.testing.expectEqual(error.Timeout, napper.failure.?);
    while (p.sleepers.pop()) |_| {}

    fibers.reactor.closed.store(true, .seq_cst);
    var refused = FiberBorrower{ .pool = &p };
    try refused.start(&fibers);
    refused.finish();
    fibers.reactor.closed.store(false, .seq_cst);
    try std.testing.expectEqual(error.Timeout, refused.failure.?);

    const nothing = struct {
        fn run(_: *thread_pool.Task) void {}
    }.run;
    var others = [_]reactor_module.Wait{ .{ .task = .{ .run = nothing } }, .{ .task = .{ .run = nothing } } };
    for (&others) |*other| try fibers.reactor.park(other, null, 0);
    var full = FiberBorrower{ .pool = &p };
    try full.start(&fibers);
    full.finish();
    try std.testing.expectEqual(error.Timeout, full.failure.?);
    p.release(held);
}
