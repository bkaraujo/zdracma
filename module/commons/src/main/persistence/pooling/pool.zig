//! `Pool`: lends connections (any resource a `Driver` can open) to threads.
//!
//! Built from `std.Io`: a mutex and a condition to block `acquire` while every connection is lent, and a list for the
//! idle ones. Limits come from `Settings` (see `settings.zig`). The pool has no thread of its own: `Keeper`
//! (`keeper.zig`) runs `maintain` and `checkLeases` on a dedicated one.
//!
//! The driver is called without the pool lock held, so opening, closing and validating may block. A pool must not move
//! once it is shared, and every lease must be given back (`release` or `discard`) before `deinit`.
const module_name: []const u8 = "persistence.pooling";

const std = @import("std");
const logger = @import("logger.zig");
const settings_module = @import("persistence/pooling/settings.zig");

const Io = std.Io;
const Allocator = std.mem.Allocator;

pub const Settings = settings_module.Settings;

/// What the pool needs from a kind of connection.
pub const Driver = struct {
    context: *anyopaque,
    /// A new connection, or null when it cannot be opened.
    open: *const fn (*anyopaque) ?*anyopaque,
    close: *const fn (*anyopaque, *anyopaque) void,
    /// Whether an idle connection still works.
    valid: *const fn (*anyopaque, *anyopaque) bool,
};

/// A lent connection: `item` is what the driver opened. Give it back with `release` or `discard`.
pub const Lease = struct {
    item: *anyopaque,
    created_us: i64,
    idle_since_us: i64,
    lent_since_us: i64 = 0,
    /// Already warned as lent for too long.
    reported: bool = false,
    node: std.DoublyLinkedList.Node = .{},
};

pub const Error = error{ Timeout, Closed, OpenFailed, OutOfMemory };

const micros_per_milli = 1000;
const nanos_per_micro = 1000;

pub const Pool = struct {
    gpa: Allocator,
    io: Io,
    mutex: Io.Mutex = .init,
    available: Io.Condition = .init,
    idle: std.ArrayList(*Lease) = .empty,
    lent: std.DoublyLinkedList = .{},
    settings: Settings,
    driver: Driver,
    /// Connections open: lent, idle, or being opened.
    total: u32 = 0,
    closed: bool = false,

    pub fn init(gpa: Allocator, io: Io, driver: Driver, settings: Settings) Pool {
        logger.trace(module_name, "pool initializing", .{});
        return .{ .gpa = gpa, .io = io, .driver = driver, .settings = settings.normalized() };
    }

    /// Closes the idle connections and frees the pool; the lent ones must be back.
    pub fn deinit(self: *Pool) void {
        logger.trace(module_name, "pool closing", .{});
        self.close();
        self.idle.deinit(self.gpa);
    }

    /// Lends a connection: an idle one, a new one while there is room, else waits up to `acquire_timeout_ms`.
    pub fn acquire(self: *Pool) Error!*Lease {
        const wait: Io.Clock.Duration = .{ .raw = .fromMilliseconds(self.settings.acquire_timeout_ms), .clock = .awake };
        const deadline = Io.Clock.Timestamp.fromNow(self.io, wait);
        while (true) {
            switch (try self.reserve(deadline)) {
                .reused => |lease| {
                    if (self.usable(lease)) {
                        logger.trace(module_name, "acquire: reused idle connection", .{});
                        return self.lend(lease);
                    }
                    logger.trace(module_name, "acquire: idle connection unusable, retiring", .{});
                    self.retire(lease);
                },
                .fresh => {
                    logger.trace(module_name, "acquire: opening new connection", .{});
                    return self.lend(try self.openLease());
                },
            }
        }
    }

    /// Gives a healthy connection back; a closed pool, or one with no memory to keep it, closes it instead.
    pub fn release(self: *Pool, lease: *Lease) void {
        logger.trace(module_name, "release", .{});
        self.unlend(lease);
        self.keep(lease);
    }

    /// Closes a connection that failed instead of giving it back; its place can be taken by a new one.
    pub fn discard(self: *Pool, lease: *Lease) void {
        logger.trace(module_name, "discard", .{});
        self.unlend(lease);
        self.retire(lease);
    }

    /// Closes the idle connections older than the timeouts, then opens until `min_idle` are idle.
    pub fn maintain(self: *Pool) void {
        const now = self.nowMicros();
        logger.trace(module_name, "maintain", .{});
        while (self.takeExpired(now)) |lease| self.retire(lease);
        while (self.reserveSpare()) {
            const lease = self.openLease() catch return;
            self.keep(lease);
        }
    }

    /// Warns once about each connection lent for longer than `lease_timeout_ms` (a leak or a stuck query); returns
    /// how many were found now. The connection stays with its borrower: it is not safe to close it from outside.
    pub fn checkLeases(self: *Pool) u32 {
        const found = self.markOverdue(self.nowMicros());
        if (found > 0) logger.warn(module_name, "{d} connection(s) lent for over {d} ms", .{ found, self.settings.lease_timeout_ms });
        return found;
    }

    fn markOverdue(self: *Pool, now: i64) u32 {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        var found: u32 = 0;
        var next = self.lent.first;
        while (next) |node| : (next = node.next) {
            const lease: *Lease = @fieldParentPtr("node", node);
            if (lease.reported or !older(now - lease.lent_since_us, self.settings.lease_timeout_ms)) continue;
            lease.reported = true;
            found += 1;
        }
        return found;
    }

    fn lend(self: *Pool, lease: *Lease) *Lease {
        lease.lent_since_us = self.nowMicros();
        lease.reported = false;
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        self.lent.append(&lease.node);
        return lease;
    }

    fn unlend(self: *Pool, lease: *Lease) void {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        self.lent.remove(&lease.node);
    }

    fn keep(self: *Pool, lease: *Lease) void {
        lease.idle_since_us = self.nowMicros();
        if (!self.park(lease)) self.retire(lease);
    }

    /// Closes the idle connections and refuses new `acquire`s; lent ones are closed as they come back.
    pub fn close(self: *Pool) void {
        self.mutex.lockUncancelable(self.io);
        self.closed = true;
        self.available.broadcast(self.io);
        self.mutex.unlock(self.io);
        while (self.takeIdle()) |lease| self.retire(lease);
    }

    pub fn idleCount(self: *Pool) usize {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        return self.idle.items.len;
    }

    /// Connections open now, lent or idle.
    pub fn size(self: *Pool) usize {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        return self.total;
    }

    const Slot = union(enum) { reused: *Lease, fresh };

    /// Under the lock: an idle connection, or a place for a new one, or wait for either.
    fn reserve(self: *Pool, deadline: Io.Clock.Timestamp) Error!Slot {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        while (true) {
            if (self.closed) return error.Closed;
            // The most recently used idle connection; the others get to expire.
            if (self.idle.pop()) |lease| return .{ .reused = lease };
            if (self.total < self.settings.max_size) {
                self.total += 1;
                return .fresh;
            }
            self.available.waitTimeout(self.io, &self.mutex, .{ .deadline = deadline }) catch return error.Timeout;
        }
    }

    /// Keeps an idle connection; false when the pool is closed or has no memory for it.
    fn park(self: *Pool, lease: *Lease) bool {
        logger.trace(module_name, "keeping idle connection", .{});
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        if (self.closed) return false;
        self.idle.append(self.gpa, lease) catch return false;
        self.available.signal(self.io);
        return true;
    }

    fn takeIdle(self: *Pool) ?*Lease {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        return self.idle.pop();
    }

    /// An idle connection past a timeout, if any.
    fn takeExpired(self: *Pool, now: i64) ?*Lease {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        for (self.idle.items, 0..) |lease, index| {
            if (self.expired(lease, now)) return self.idle.orderedRemove(index);
        }
        return null;
    }

    fn expired(self: *const Pool, lease: *const Lease, now: i64) bool {
        return older(now - lease.created_us, self.settings.max_lifetime_ms) or
            older(now - lease.idle_since_us, self.settings.idle_timeout_ms);
    }

    /// Reserves a place for one more idle connection while fewer than `min_idle` are open.
    fn reserveSpare(self: *Pool) bool {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        if (self.closed or self.total >= self.settings.max_size or self.idle.items.len >= self.settings.min_idle) return false;
        self.total += 1;
        return true;
    }

    fn usable(self: *Pool, lease: *Lease) bool {
        if (self.expired(lease, self.nowMicros())) return false;
        return !self.settings.validate_on_acquire or self.driver.valid(self.driver.context, lease.item);
    }

    /// Opens into a place `reserve` made; gives the place back when the driver fails or there is no memory for the lease.
    fn openLease(self: *Pool) Error!*Lease {
        const item = self.driver.open(self.driver.context) orelse {
            logger.trace(module_name, "open failed", .{});
            self.forget();
            return error.OpenFailed;
        };
        const lease = self.gpa.create(Lease) catch {
            self.driver.close(self.driver.context, item);
            self.forget();
            return error.OutOfMemory;
        };
        const now = self.nowMicros();
        lease.* = .{ .item = item, .created_us = now, .idle_since_us = now };
        return lease;
    }

    /// Closes the connection of a lease and frees its place for a waiting `acquire`.
    fn retire(self: *Pool, lease: *Lease) void {
        logger.trace(module_name, "closing connection", .{});
        self.driver.close(self.driver.context, lease.item);
        self.gpa.destroy(lease);
        self.forget();
    }

    fn forget(self: *Pool) void {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        self.total -= 1;
        self.available.signal(self.io);
    }

    fn nowMicros(self: *const Pool) i64 {
        const stamp = Io.Clock.awake.now(self.io);
        return @intCast(@divTrunc(stamp.nanoseconds, nanos_per_micro));
    }
};

/// Whether `elapsed_us` is past `limit_ms`; a limit of 0 is no limit.
fn older(elapsed_us: i64, limit_ms: u32) bool {
    return limit_ms != 0 and elapsed_us > @as(i64, limit_ms) * micros_per_milli;
}
