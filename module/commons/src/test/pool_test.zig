const std = @import("std");
const pool = @import("persistence/pooling/pool.zig");

const Pool = pool.Pool;

/// A driver that counts what the pool does and can be told to fail.
const Fake = struct {
    opened: u32 = 0,
    closed: u32 = 0,
    fail_open: bool = false,
    healthy: bool = true,

    fn driver(self: *Fake) pool.Driver {
        return .{ .context = self, .open = &open, .close = &close, .valid = &valid };
    }

    fn from(context: *anyopaque) *Fake {
        return @ptrCast(@alignCast(context));
    }

    fn open(context: *anyopaque) ?*anyopaque {
        const self = from(context);
        if (self.fail_open) return null;
        self.opened += 1;
        return @ptrFromInt(self.opened);
    }

    fn close(context: *anyopaque, _: *anyopaque) void {
        from(context).closed += 1;
    }

    fn valid(context: *anyopaque, _: *anyopaque) bool {
        return from(context).healthy;
    }
};

fn sleepMs(ms: u32) void {
    std.Io.sleep(std.testing.io, .fromMilliseconds(ms), .awake) catch {};
}

test "reuses a released connection" {
    var fake = Fake{};
    var p = Pool.init(std.testing.allocator, std.testing.io, fake.driver(), .{ .max_size = 2 });
    defer p.deinit();
    const first = try p.acquire();
    p.release(first);
    const second = try p.acquire();
    try std.testing.expectEqual(first, second);
    try std.testing.expectEqual(1, fake.opened);
    try std.testing.expectEqual(1, p.size());
    p.release(second);
    try std.testing.expectEqual(1, p.idleCount());
}

test "times out when every connection is lent" {
    var fake = Fake{};
    var p = Pool.init(std.testing.allocator, std.testing.io, fake.driver(), .{ .max_size = 1, .acquire_timeout_ms = 20 });
    defer p.deinit();
    const held = try p.acquire();
    try std.testing.expectError(error.Timeout, p.acquire());
    p.release(held);
}

test "a waiting acquire gets the connection that comes back" {
    var fake = Fake{};
    var p = Pool.init(std.testing.allocator, std.testing.io, fake.driver(), .{ .max_size = 1, .acquire_timeout_ms = 5000 });
    defer p.deinit();
    const held = try p.acquire();
    const Waiter = struct {
        fn run(target: *Pool, out: *?*pool.Lease) void {
            out.* = target.acquire() catch null;
        }
    };
    var got: ?*pool.Lease = null;
    const thread = try std.Thread.spawn(.{}, Waiter.run, .{ &p, &got });
    sleepMs(30);
    p.release(held);
    thread.join();
    try std.testing.expectEqual(held, got);
    if (got) |lease| p.release(lease);
}

test "an open that fails gives the place back" {
    var fake = Fake{ .fail_open = true };
    var p = Pool.init(std.testing.allocator, std.testing.io, fake.driver(), .{ .max_size = 1 });
    defer p.deinit();
    try std.testing.expectError(error.OpenFailed, p.acquire());
    try std.testing.expectEqual(0, p.size());
    fake.fail_open = false;
    p.release(try p.acquire());
}

test "discard closes the connection and frees its place" {
    var fake = Fake{};
    var p = Pool.init(std.testing.allocator, std.testing.io, fake.driver(), .{ .max_size = 1 });
    defer p.deinit();
    p.discard(try p.acquire());
    try std.testing.expectEqual(1, fake.closed);
    try std.testing.expectEqual(0, p.size());
    p.release(try p.acquire());
    try std.testing.expectEqual(2, fake.opened);
}

test "an invalid idle connection is replaced; validation can be off" {
    var fake = Fake{};
    var p = Pool.init(std.testing.allocator, std.testing.io, fake.driver(), .{ .max_size = 1 });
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

test "connections past their lifetime or idle timeout are not lent" {
    var fake = Fake{};
    var p = Pool.init(std.testing.allocator, std.testing.io, fake.driver(), .{ .max_size = 1, .idle_timeout_ms = 10, .max_lifetime_ms = 0 });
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

test "maintain ages out idle connections and keeps min_idle" {
    var fake = Fake{};
    var p = Pool.init(std.testing.allocator, std.testing.io, fake.driver(), .{ .max_size = 3, .min_idle = 2, .idle_timeout_ms = 10, .max_lifetime_ms = 0 });
    defer p.deinit();
    p.maintain();
    try std.testing.expectEqual(2, p.idleCount());
    sleepMs(30);
    p.maintain();
    try std.testing.expectEqual(2, p.idleCount());
    try std.testing.expectEqual(4, fake.opened);
    try std.testing.expectEqual(2, fake.closed);
    p.settings.max_size = 2;
    p.settings.min_idle = 3;
    p.maintain();
    try std.testing.expectEqual(4, fake.opened);
}

test "maintain stops when the driver cannot open" {
    var fake = Fake{ .fail_open = true };
    var p = Pool.init(std.testing.allocator, std.testing.io, fake.driver(), .{ .min_idle = 2 });
    defer p.deinit();
    p.maintain();
    try std.testing.expectEqual(0, p.size());
}

test "close refuses acquire and closes what comes back" {
    var fake = Fake{};
    var p = Pool.init(std.testing.allocator, std.testing.io, fake.driver(), .{ .max_size = 2 });
    defer p.deinit();
    const lent = try p.acquire();
    p.release(try p.acquire());
    p.close();
    try std.testing.expectEqual(1, fake.closed);
    try std.testing.expectError(error.Closed, p.acquire());
    p.release(lent);
    try std.testing.expectEqual(2, fake.closed);
    try std.testing.expectEqual(0, p.size());
}

test "settings are normalized when the pool is made" {
    var fake = Fake{};
    var p = Pool.init(std.testing.allocator, std.testing.io, fake.driver(), .{ .max_size = 0, .min_idle = 5, .maintenance_interval_ms = 0 });
    defer p.deinit();
    try std.testing.expectEqual(1, p.settings.max_size);
    try std.testing.expectEqual(1, p.settings.min_idle);
    try std.testing.expectEqual(1, p.settings.maintenance_interval_ms);
}

test "a connection lent for too long is reported once" {
    var fake = Fake{};
    var p = Pool.init(std.testing.allocator, std.testing.io, fake.driver(), .{ .max_size = 2, .lease_timeout_ms = 10 });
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

test "the keeper thread maintains the pool until stopped" {
    var fake = Fake{};
    var p = Pool.init(std.testing.allocator, std.testing.io, fake.driver(), .{ .min_idle = 1, .maintenance_interval_ms = 5 });
    defer p.deinit();

    const Keeper = @import("persistence/pooling/keeper.zig").Keeper;
    var keeper = Keeper.init(&p, std.testing.io);
    try keeper.start();
    sleepMs(40);
    keeper.stop();
    try std.testing.expectEqual(1, p.idleCount());
}

test "a lease that cannot be allocated closes the connection and gives the place back" {
    var fake = Fake{};
    var failing = std.testing.FailingAllocator.init(std.testing.allocator, .{ .fail_index = 0 });
    var p = Pool.init(failing.allocator(), std.testing.io, fake.driver(), .{ .max_size = 1 });
    defer p.deinit();
    try std.testing.expectError(error.OutOfMemory, p.acquire());
    try std.testing.expectEqual(1, fake.closed);
    try std.testing.expectEqual(0, p.size());
}

test "a connection that cannot be kept idle is closed" {
    var fake = Fake{};
    var failing = std.testing.FailingAllocator.init(std.testing.allocator, .{ .fail_index = 1 });
    var p = Pool.init(failing.allocator(), std.testing.io, fake.driver(), .{ .max_size = 1 });
    defer p.deinit();
    p.release(try p.acquire());
    try std.testing.expectEqual(1, fake.closed);
    try std.testing.expectEqual(0, p.size());
    try std.testing.expectEqual(0, p.idleCount());
}
