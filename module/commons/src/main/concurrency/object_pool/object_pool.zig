//! The functions of `ObjectPool(T)`: lends objects that are costly to make (database connections, HTTP connection
//! buffers) and keeps them for the next borrower, within the limits of `PoolSettings` (`settings.zig`).
//!
//! No lock: each object lives in a slot fixed at `init`, and a slot is either on the idle stack, on the free stack (no
//! object) or with whoever popped it, so only that thread touches its fields. Both stacks are lock-free
//! (`index_stack.zig`). A borrower with nothing to take sleeps on a futex over `epoch`, which every slot given
//! back moves on; waking is not in order, so a newcomer may take the object first and the woken one waits again. A
//! borrower in a `Fiber` parks on the `Reactor` instead, so its thread goes on with other work: it holds a reactor slot,
//! queues its ticket in `sleepers`, and whoever gives a slot back cancels the first live ticket, armed or not yet.
//!
//! `maintain` never empties the idle stack: it takes an object it has to close where it lies (`hold`, a swap of the
//! state of its slot) and leaves the slot there `hollow`, for whoever pops it to pass on to the free stack. A borrower
//! that pops a slot `maintain` holds goes on as if it were not there, and `maintain` puts it back itself (`settle`).
//!
//! The factory is called with no lock held, so making, checking and closing objects may block. `maintain` and
//! `checkLeases` are called from outside (`lookAfter`, run by a `Periodic`). The pool must not move once shared, and
//! every lease must be back before `deinit`. `self` is a pointer to an `ObjectPool` of any type.
const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const nanos_per_milli = std.time.ns_per_ms;

const atomics = @import("concurrency/atomics.zig");
const fibers = @import("concurrency/fiber/types.zig");
const types = @import("concurrency/object_pool/types.zig");
const logger = @import("logger.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.concurrency.object_pool";

/// Fibers waiting at once whose tickets are queued; past them, a fiber looks again every `nap_ms`.
const sleeper_capacity = 1024;
const nap_ms = 5;
/// How often a borrower that waits for want of room at the maker tries to make an object again.
const crowded_ms = 250;

/// Tests only: the epoch moves on just before a parking fiber looks at it, as when a slot comes back meanwhile.
pub var slip_epoch: bool = false;

/// Tests only: runs between the look at an idle object that expired and its hold, as another thread may.
pub var before_hold: ?struct { context: *anyopaque, call: *const fn (*anyopaque) void } = null;

/// `Factory.crowded` of who always has room.
pub fn never(_: *anyopaque) bool {
    return false;
}

/// Allocates the slots of a new pool, all of them free.
pub fn open(self: anytype) Allocator.Error!void {
    const Pool = @TypeOf(self.*);
    logger.debug(module_name, "pool {s} initializing", .{self.name});
    const most = self.settings.max_size;
    self.slots = try self.gpa.alloc(Pool.Slot, most);
    errdefer self.gpa.free(self.slots);
    self.links = try self.gpa.alloc(std.atomic.Value(u32), most);
    errdefer self.gpa.free(self.links);
    self.sleepers = try @import("concurrency/ring/types.zig").Ring(types.Sleeper).init(self.gpa, sleeper_capacity);
    @memset(self.slots, .{});
    var index = most;
    while (index > 0) : (index -= 1) self.free.push(self.links, index - 1);
    logger.debug(module_name, "pool {s} opened (up to {d})", .{ self.name, most });
}

/// Closes the pool and the idle objects, then frees; every lease must be back.
pub fn deinit(self: anytype) void {
    self.close();
    closeIdle(self);
    self.sleepers.deinit(self.gpa);
    self.gpa.free(self.links);
    self.gpa.free(self.slots);
    logger.debug(module_name, "pool {s} closed", .{self.name});
}

/// Refuses new borrowers, wakes the waiting ones and closes the idle objects; lent ones close as they come back.
pub fn close(self: anytype) void {
    if (self.closed.swap(true, .seq_cst)) return;
    const counts = count(self);
    logger.debug(module_name, "pool {s} closing ({d} idle, {d} lent)", .{ self.name, counts.idle, counts.lent });
    closeIdle(self);
    signal(self, std.math.maxInt(u32));
}

/// An idle object, a new one while there is room, else waits up to `acquire_timeout_ms`. With no room where the
/// objects are made (`Factory.crowded`) and some lent, it waits for those too.
pub fn acquire(self: anytype) types.PoolError!@TypeOf(self.*).Lease {
    const deadline = clock(self) + @as(i64, self.settings.acquire_timeout_ms) * nanos_per_milli;
    while (true) {
        var crowded = false;
        var seen = self.epoch.load(.seq_cst);
        const made = self.tryAcquire() catch |err| failed: {
            if (err != error.CreateFailed or !isCrowded(self)) return err;
            crowded = true;
            // What came back while the maker refused is taken; what comes from now on moves the epoch.
            seen = self.epoch.load(.seq_cst);
            break :failed takeIdle(self);
        };
        if (made) |lease| return lease;
        const left = deadline - clock(self);
        if (left <= 0) {
            _ = self.timeouts.fetchAdd(1, .monotonic);
            // A slot the maker refused to fill came back without waking anyone: another borrower looks again.
            signal(self, 1);
            return error.Timeout;
        }
        sleep(self, seen, if (crowded) @min(left, crowded_ms * nanos_per_milli) else left);
    }
}

/// No room for one more object where they are made, and one of this pool to wait for: lent, idle, being looked at
/// or being made by another borrower.
fn isCrowded(self: anytype) bool {
    if (!self.factory.crowded(self.factory.context)) return false;
    for (self.slots) |*slot| switch (slot.state.load(.acquire)) {
        .empty, .hollow => {},
        .making, .idle, .taken, .lent, .held => return true,
    };
    return false;
}

/// `acquire` that does not wait: null when every object is lent.
pub fn tryAcquire(self: anytype) types.PoolError!?@TypeOf(self.*).Lease {
    if (self.closed.load(.seq_cst)) return error.Closed;
    if (takeIdle(self)) |lease| return lease;
    const index = self.free.pop(self.links) orelse return null;
    try create(self, index);
    return lend(self, index);
}

/// An idle object that still serves, lent; the others on the way are closed.
fn takeIdle(self: anytype) ?@TypeOf(self.*).Lease {
    while (popIdle(self)) |index| {
        if (usable(self, index)) return lend(self, index);
        retire(self, index, .unusable);
    }
    return null;
}

/// Gives an object back; one that is not sound, or whose pool is closed, is closed instead.
pub fn release(self: anytype, lease: @TypeOf(self.*).Lease) void {
    if (!self.factory.sound(self.factory.context, lease.object)) return retire(self, lease.index, .unusable);
    self.slots[lease.index].idle_since_ns.store(clock(self), .monotonic);
    putIdle(self, lease.index);
    signal(self, 1);
    // `close` may have emptied the idle stack just before the push.
    if (self.closed.load(.seq_cst)) closeIdle(self);
}

/// Closes an object that failed instead of giving it back; its place can be taken by a new one.
pub fn discard(self: anytype, lease: @TypeOf(self.*).Lease) void {
    retire(self, lease.index, .discarded);
}

/// Closes the idle objects past a timeout, then makes objects until `min_idle` are idle.
pub fn maintain(self: anytype) void {
    if (self.maintaining.swap(true, .acquire)) return;
    defer self.maintaining.store(false, .release);
    const closed = expire(self);
    const opened = refill(self);
    if (closed + opened > 0) logger.trace(module_name, "pool {s} maintain: {d} closed, {d} opened", .{ self.name, closed, opened });
}

/// Warns once about each object lent for longer than `lease_timeout_ms` (a leak or a stuck query) and returns how
/// many were found now. The object stays with its borrower: closing it from outside is not safe.
pub fn checkLeases(self: anytype) u32 {
    const now = clock(self);
    var found: u32 = 0;
    for (self.slots) |*slot| {
        if (slot.state.load(.acquire) != .lent) continue;
        if (!older(now - slot.lent_since_ns.load(.monotonic), self.settings.lease_timeout_ms)) continue;
        if (slot.reported.swap(true, .monotonic)) continue;
        found += 1;
    }
    if (found > 0) logger.warn(module_name, "pool {s}: {d} {s}(s) lent for over {d} ms", .{
        self.name, found, self.factory.noun, self.settings.lease_timeout_ms,
    });
    return found;
}

pub fn idleCount(self: anytype) u32 {
    return self.idle_count.load(.monotonic);
}

/// Objects alive now, lent or idle.
pub fn size(self: anytype) u32 {
    const counts = count(self);
    return counts.idle + counts.lent;
}

pub fn stats(self: anytype) @TypeOf(self.*).Stats {
    const counts = count(self);
    const now = clock(self);
    var stuck: u32 = 0;
    for (self.slots) |*slot| {
        if (slot.state.load(.acquire) != .lent) continue;
        stuck += @intFromBool(older(now - slot.lent_since_ns.load(.monotonic), self.settings.lease_timeout_ms));
    }
    return .{
        .max = self.settings.max_size,
        .idle = counts.idle,
        .lent = counts.lent,
        .waiting = self.waiters.load(.monotonic),
        .timeouts = self.timeouts.load(.monotonic),
        .stuck = stuck,
    };
}

/// A snapshot, not exact while others borrow and give back.
fn count(self: anytype) types.Counts {
    var counts: types.Counts = .{};
    for (self.slots) |*slot| switch (slot.state.load(.monotonic)) {
        .empty, .making, .taken, .held, .hollow => {},
        .idle => counts.idle += 1,
        .lent => counts.lent += 1,
    };
    return counts;
}

fn create(self: anytype, index: u32) types.PoolError!void {
    const state = &self.slots[index].state;
    state.store(.making, .release);
    if (fill(self, index)) return;
    state.store(.empty, .release);
    self.free.push(self.links, index);
    // With no room at the maker the place serves nobody else either: waking the next borrower would only have it
    // refused in turn. Each tries again by itself, and what is lent wakes them as it comes back.
    if (!isCrowded(self)) signal(self, 1);
    return error.CreateFailed;
}

/// Makes the object of a slot of the caller; false when it cannot be made.
fn fill(self: anytype, index: u32) bool {
    const object = self.factory.create(self.factory.context) orelse {
        logger.trace(module_name, "pool {s}: cannot create {s}", .{ self.name, self.factory.noun });
        return false;
    };
    const slot = &self.slots[index];
    const now = clock(self);
    slot.object = object;
    slot.created_ns.store(now, .monotonic);
    slot.idle_since_ns.store(now, .monotonic);
    return true;
}

fn lend(self: anytype, index: u32) @TypeOf(self.*).Lease {
    const slot = &self.slots[index];
    slot.lent_since_ns.store(clock(self), .monotonic);
    slot.reported.store(false, .monotonic);
    slot.state.store(.lent, .release);
    return .{ .index = index, .object = slot.object };
}

fn usable(self: anytype, index: u32) bool {
    const slot = &self.slots[index];
    if (expired(self, slot, clock(self), self.idleCount() >= self.settings.min_idle)) return false;
    return !self.settings.validate_on_acquire or self.factory.valid(self.factory.context, slot.object);
}

/// Past its lifetime, or idle past the timeout while other idle objects keep `min_idle` (`spare`): the last
/// `min_idle` stay open however long they wait, instead of being closed and opened again.
fn expired(self: anytype, slot: *const @TypeOf(self.*).Slot, now: i64, spare: bool) bool {
    return older(now - slot.created_ns.load(.monotonic), self.settings.max_lifetime_ms) or
        (spare and older(now - slot.idle_since_ns.load(.monotonic), self.settings.idle_timeout_ms));
}

/// Closes the object of a slot held by the caller and frees the slot for a new one.
fn retire(self: anytype, index: u32, reason: types.Reason) void {
    empty(self, index, reason);
    self.slots[index].state.store(.empty, .monotonic);
    self.free.push(self.links, index);
    signal(self, 1);
}

/// Closes the object of a slot of the caller.
fn empty(self: anytype, index: u32, reason: types.Reason) void {
    logger.trace(module_name, "pool {s}: closing {t} {s}", .{ self.name, reason, self.factory.noun });
    self.factory.destroy(self.factory.context, self.slots[index].object);
}

fn closeIdle(self: anytype) void {
    while (popIdle(self)) |index| retire(self, index, .idle);
}

/// Closes the idle objects that expired, the one idle for longest first, each taken from where it lies: the others
/// can be borrowed all along.
fn expire(self: anytype) u32 {
    const now = clock(self);
    var closed: u32 = 0;
    // At most one turn a slot: one that was borrowed and came back meanwhile is not looked for again.
    for (0..self.slots.len) |_| {
        const spare = self.idleCount() > self.settings.min_idle;
        const index = stalest(self, now, spare) orelse break;
        if (comptime builtin.is_test) {
            if (before_hold) |hook| hook.call(hook.context);
        }
        if (!hold(self, index, .idle)) continue;
        _ = self.idle_count.fetchSub(1, .monotonic);
        // It may have been borrowed, or replaced, between the look and the hold.
        if (!expired(self, &self.slots[index], now, spare)) {
            settle(self, index, .idle);
            continue;
        }
        empty(self, index, .expired);
        settle(self, index, .hollow);
        closed += 1;
    }
    return closed;
}

/// The idle slot past a timeout that is idle for longest, if any.
fn stalest(self: anytype, now: i64, spare: bool) ?u32 {
    var found: ?u32 = null;
    var since: i64 = std.math.maxInt(i64);
    for (self.slots, 0..) |*slot, index| {
        if (slot.state.load(.acquire) != .idle or !expired(self, slot, now, spare)) continue;
        const idle_since = slot.idle_since_ns.load(.monotonic);
        if (idle_since >= since) continue;
        since = idle_since;
        found = @intCast(index);
    }
    return found;
}

/// Makes objects until `min_idle` are idle, while there is room: in a free slot, or in one left hollow.
fn refill(self: anytype) u32 {
    var opened: u32 = 0;
    while (!self.closed.load(.seq_cst) and self.idleCount() < self.settings.min_idle) : (opened += 1) {
        if (self.free.pop(self.links)) |index| {
            create(self, index) catch break;
            putIdle(self, index);
            signal(self, 1);
            continue;
        }
        const index = hollow(self) orelse break;
        if (!fill(self, index)) {
            settle(self, index, .hollow);
            break;
        }
        settle(self, index, .idle);
    }
    // `close` may have emptied the idle stack just before the last one was put there.
    if (self.closed.load(.seq_cst)) closeIdle(self);
    return opened;
}

/// A hollow slot, now held.
fn hollow(self: anytype) ?u32 {
    for (0..self.slots.len) |index| {
        if (hold(self, @intCast(index), .hollow)) return @intCast(index);
    }
    return null;
}

/// Takes the slot from where it lies in the idle stack, if it is still `from`.
fn hold(self: anytype, index: u32, from: types.State) bool {
    return turn(self, index, from, .held);
}

/// Ends a `hold`, the slot now `into`: `idle` with an object, `hollow` without. It stays where it was in the idle
/// stack, or goes back to a stack when it was popped meanwhile.
fn settle(self: anytype, index: u32, into: types.State) void {
    if (into == .idle) _ = self.idle_count.fetchAdd(1, .monotonic);
    if (!turn(self, index, .held, into)) {
        self.slots[index].state.store(if (into == .idle) .idle else .empty, .release);
        (if (into == .idle) &self.idle else &self.free).push(self.links, index);
    }
    signal(self, 1);
}

/// Moves the state of a slot from `from` to `to`; false when it is another.
fn turn(self: anytype, index: u32, from: types.State, to: types.State) bool {
    const state = &self.slots[index].state;
    var seen = state.load(.seq_cst);
    while (seen == from) seen = atomics.swap(types.State, state, from, to, .seq_cst) orelse return true;
    return false;
}

fn putIdle(self: anytype, index: u32) void {
    _ = self.idle_count.fetchAdd(1, .monotonic);
    self.slots[index].state.store(.idle, .release);
    self.idle.push(self.links, index);
}

/// An idle object, now of the caller. A hollow slot on the way goes to the free stack; one that is held is left to
/// `maintain`.
fn popIdle(self: anytype) ?u32 {
    while (self.idle.pop(self.links)) |index| {
        switch (self.slots[index].state.swap(.taken, .seq_cst)) {
            .idle => {
                _ = self.idle_count.fetchSub(1, .monotonic);
                return index;
            },
            .hollow => {
                self.slots[index].state.store(.empty, .monotonic);
                self.free.push(self.links, index);
                signal(self, 1);
            },
            // Held: `settle` finds it taken.
            else => {},
        }
    }
    return null;
}

/// Moves `epoch` on and wakes up to `wanted` borrowers waiting for a slot: threads and fibers.
fn signal(self: anytype, wanted: u32) void {
    _ = self.epoch.fetchAdd(1, .seq_cst);
    if (self.waiters.load(.seq_cst) == 0) return;
    self.io.futexWake(u32, &self.epoch.raw, wanted);
    var woken: u32 = 0;
    while (woken < wanted) {
        const sleeper = self.sleepers.pop() orelse return;
        if (sleeper.reactor.cancelTicket(sleeper.ticket)) woken += 1;
    }
}

fn sleep(self: anytype, seen: u32, left_ns: i64) void {
    if (comptime fibers.fibers_supported) {
        const running = @import("concurrency/fiber/fiber.zig");
        if (running.current()) |fiber| {
            if (park(self, fiber, seen, left_ns)) return;
        }
    }
    _ = self.waiters.fetchAdd(1, .seq_cst);
    defer _ = self.waiters.fetchSub(1, .seq_cst);
    _ = atomics.waitAtMost(self.io, &self.epoch, seen, left_ns);
}

/// Parks the fiber until a slot comes back or `left_ns` passes; false when the reactor will not park it.
fn park(self: anytype, fiber: *fibers.Fiber, seen: u32, left_ns: i64) bool {
    const ticket = fiber.hold() catch return false;
    const queued = self.sleepers.push(.{ .reactor = fiber.reactor, .ticket = ticket });
    // With `signal`, which moves `epoch` on before it looks at `waiters`: it finds this ticket, or this finds the
    // epoch moved and ends the park itself.
    _ = self.waiters.fetchAdd(1, .seq_cst);
    defer _ = self.waiters.fetchSub(1, .seq_cst);
    if (comptime builtin.is_test) {
        if (slip_epoch) {
            slip_epoch = false;
            _ = self.epoch.fetchAdd(1, .seq_cst);
        }
    }
    if (self.epoch.load(.seq_cst) != seen) _ = fiber.reactor.cancelTicket(ticket);
    const left_ms: u32 = @intCast(@min(@divTrunc(left_ns + nanos_per_milli - 1, nanos_per_milli), std.math.maxInt(u32)));
    _ = fiber.park(null, .readable, if (queued) left_ms else @min(left_ms, nap_ms)) catch return false;
    return true;
}

fn clock(self: anytype) i64 {
    return @intCast(std.Io.Clock.awake.now(self.io).nanoseconds);
}

/// Whether `elapsed_ns` is past `limit_ms`; a limit of 0 is no limit.
fn older(elapsed_ns: i64, limit_ms: u32) bool {
    return limit_ms != 0 and elapsed_ns > @as(i64, limit_ms) * nanos_per_milli;
}
