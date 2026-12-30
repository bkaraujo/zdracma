//! `ObjectPool(T)`: lends objects that are costly to make (database connections, HTTP connection buffers) and keeps
//! them for the next borrower, within the limits of `Settings` (`settings.zig`).
//!
//! No lock: each object lives in a slot fixed at `init`, and a slot is either on the idle stack, on the free stack (no
//! object) or with whoever popped it, so only that thread touches its fields. Both stacks are lock-free (Treiber) with a
//! tag in the head against ABA. A borrower with nothing to take sleeps on a futex over `epoch`, which every slot given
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
//! every lease must be back before `deinit`.
const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const nanos_per_milli = std.time.ns_per_ms;

const atomics = @import("concurrency/atomics.zig");
const fiber_module = @import("concurrency/fiber.zig");
const Reactor = @import("concurrency/reactor.zig").Reactor;
const Ring = @import("concurrency/ring.zig").Ring;
const settings_module = @import("concurrency/settings.zig");
pub const Settings = settings_module.Settings;
const logger = @import("logger.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.concurrency";

/// Why no object was lent: none came back within `acquire_timeout_ms`, the pool closed, or the factory made none.
pub const Error = error{ Timeout, Closed, CreateFailed };

/// Fibers waiting at once whose tickets are queued; past them, a fiber looks again every `nap_ms`.
const sleeper_capacity = 1024;
const nap_ms = 5;
/// How often a borrower that waits for want of room at the maker tries to make an object again.
const crowded_ms = 250;

/// Tests only: the epoch moves on just before a parking fiber looks at it, as when a slot comes back meanwhile.
pub var slip_epoch: bool = false;

/// Tests only: runs between the look at an idle object that expired and its hold, as another thread may.
pub var before_hold: ?struct { context: *anyopaque, call: *const fn (*anyopaque) void } = null;

/// A fiber waiting for a slot: the reactor slot it holds.
const Sleeper = struct { reactor: *Reactor, ticket: u64 };

/// How the pool makes, checks and closes its objects.
pub fn Factory(comptime T: type) type {
    return struct {
        context: *anyopaque,
        /// A new object, or null when it cannot be made.
        create: *const fn (context: *anyopaque) ?*T,
        destroy: *const fn (context: *anyopaque, object: *T) void,
        /// Whether an idle object still works.
        valid: *const fn (context: *anyopaque, object: *T) bool,
        /// Whether an object given back may be kept, as far as what it knows of itself: called at each `release`, so it
        /// must not wait. One that may not is closed, whatever `validate_on_acquire` says.
        sound: *const fn (context: *anyopaque, object: *T) bool = always,
        /// Whether the last object could not be made for want of room where they are made (the server takes no more
        /// connections), and not because it cannot be reached: `acquire` then waits for one that is lent.
        crowded: *const fn (context: *anyopaque) bool = never,
        /// What the objects are called in the log.
        noun: []const u8 = "object",

        // coverage: off
        fn always(_: *anyopaque, _: *T) bool {
            return true;
        }

        fn never(_: *anyopaque) bool {
            return false;
        }
    };
}

/// Where a slot is and whether it has an object, which says who may touch it.
const State = enum(u8) {
    /// No object: on the free stack, or with who popped it.
    empty,
    /// Popped from the free stack, its object being made.
    making,
    /// On the idle stack, with its object.
    idle,
    /// Popped from the idle stack, by who looks whether its object still serves; or while `maintain` held it, which then
    /// puts the slot back.
    taken,
    lent,
    /// On the idle stack, but its object is with `maintain`.
    held,
    /// On the idle stack without an object: `maintain` closed it.
    hollow,
};

/// Why an object is closed, as the log says it.
const Reason = enum { idle, expired, discarded, unusable };

/// A lock-free stack of slot indices: the head keeps the index + 1 (0 is empty) and, above it, a tag that each change
/// moves on. Sequentially consistent, so a push followed by a look at `closed` pairs with `close` (see `release`).
const Stack = struct {
    head: std.atomic.Value(u64) = .init(0),

    fn push(self: *Stack, links: []std.atomic.Value(u32), index: u32) void {
        var head = self.head.load(.seq_cst);
        while (true) {
            links[index].store(@truncate(head), .monotonic);
            const new = (tagOf(head) +% 1) << 32 | (index + 1);
            head = atomics.swap(u64, &self.head, head, new, .seq_cst) orelse return;
        }
    }

    fn pop(self: *Stack, links: []std.atomic.Value(u32)) ?u32 {
        var head = self.head.load(.seq_cst);
        while (true) {
            const top: u32 = @truncate(head);
            if (top == 0) return null;
            const new = (tagOf(head) +% 1) << 32 | links[top - 1].load(.monotonic);
            head = atomics.swap(u64, &self.head, head, new, .seq_cst) orelse return top - 1;
        }
    }

    fn tagOf(head: u64) u64 {
        return head >> 32;
    }
};

pub fn ObjectPool(comptime T: type) type {
    return struct {
        const Self = @This();

        /// A lent object; give it back with `release` or `discard`.
        pub const Lease = struct { index: u32, object: *T };

        /// The place of one object, reused by the ones that come after it. The times are of `clock`, in nanoseconds.
        const Slot = struct {
            object: *T = undefined,
            /// Read by `maintain` to find what to close, and again once it holds the slot.
            created_ns: std.atomic.Value(i64) = .init(0),
            idle_since_ns: std.atomic.Value(i64) = .init(0),
            /// Read by `checkLeases` while the borrower holds it.
            lent_since_ns: std.atomic.Value(i64) = .init(0),
            reported: std.atomic.Value(bool) = .init(false),
            /// Read by `count` and `checkLeases`, swapped by `popIdle`, `hold` and `settle`; the rest belongs to whoever has
            /// the slot.
            state: std.atomic.Value(State) = .init(.empty),
        };

        gpa: Allocator,
        io: std.Io,
        name: []const u8,
        factory: Factory(T),
        settings: Settings,
        slots: []Slot,
        links: []std.atomic.Value(u32),
        idle: Stack = .{},
        free: Stack = .{},
        idle_count: std.atomic.Value(u32) = .init(0),
        epoch: std.atomic.Value(u32) = .init(0),
        waiters: std.atomic.Value(u32) = .init(0),
        /// `acquire` calls that gave up waiting, since the pool began.
        timeouts: std.atomic.Value(u32) = .init(0),
        closed: std.atomic.Value(bool) = .init(false),
        /// Keeps a second caller out of `maintain`.
        maintaining: std.atomic.Value(bool) = .init(false),
        /// The fibers waiting for a slot, oldest first; some may have stopped waiting.
        sleepers: Ring(Sleeper),

        pub fn init(gpa: Allocator, io: std.Io, name: []const u8, factory: Factory(T), wanted: Settings) Allocator.Error!Self {
            logger.debug(module_name, "pool {s} initializing", .{name});
            const settings = wanted.normalized();
            const slots = try gpa.alloc(Slot, settings.max_size);
            errdefer gpa.free(slots);
            const links = try gpa.alloc(std.atomic.Value(u32), settings.max_size);
            errdefer gpa.free(links);
            const sleepers = try Ring(Sleeper).init(gpa, sleeper_capacity);
            @memset(slots, .{});
            var self: Self = .{
                .gpa = gpa,
                .io = io,
                .name = name,
                .factory = factory,
                .settings = settings,
                .slots = slots,
                .links = links,
                .sleepers = sleepers,
            };
            var index = settings.max_size;
            while (index > 0) : (index -= 1) self.free.push(links, index - 1);
            logger.debug(module_name, "pool {s} opened (up to {d})", .{ name, settings.max_size });
            return self;
        }

        /// Closes the pool and the idle objects, then frees; every lease must be back.
        pub fn deinit(self: *Self) void {
            self.close();
            self.closeIdle();
            self.sleepers.deinit(self.gpa);
            self.gpa.free(self.links);
            self.gpa.free(self.slots);
            logger.debug(module_name, "pool {s} closed", .{self.name});
        }

        /// Refuses new borrowers, wakes the waiting ones and closes the idle objects; lent ones close as they come back.
        pub fn close(self: *Self) void {
            if (self.closed.swap(true, .seq_cst)) return;
            const counts = self.count();
            logger.debug(module_name, "pool {s} closing ({d} idle, {d} lent)", .{ self.name, counts.idle, counts.lent });
            self.closeIdle();
            self.signal(std.math.maxInt(u32));
        }

        /// An idle object, a new one while there is room, else waits up to `acquire_timeout_ms`. With no room where the
        /// objects are made (`Factory.crowded`) and some lent, it waits for those too.
        pub fn acquire(self: *Self) Error!Lease {
            const deadline = self.clock() + @as(i64, self.settings.acquire_timeout_ms) * nanos_per_milli;
            while (true) {
                var crowded = false;
                var seen = self.epoch.load(.seq_cst);
                const made = self.tryAcquire() catch |err| failed: {
                    if (err != error.CreateFailed or !self.isCrowded()) return err;
                    crowded = true;
                    // What came back while the maker refused is taken; what comes from now on moves the epoch.
                    seen = self.epoch.load(.seq_cst);
                    break :failed self.takeIdle();
                };
                if (made) |lease| return lease;
                const left = deadline - self.clock();
                if (left <= 0) {
                    _ = self.timeouts.fetchAdd(1, .monotonic);
                    // A slot the maker refused to fill came back without waking anyone: another borrower looks again.
                    self.signal(1);
                    return error.Timeout;
                }
                self.sleep(seen, if (crowded) @min(left, crowded_ms * nanos_per_milli) else left);
            }
        }

        /// No room for one more object where they are made, and one of this pool to wait for: lent, idle, being looked at
        /// or being made by another borrower.
        fn isCrowded(self: *const Self) bool {
            if (!self.factory.crowded(self.factory.context)) return false;
            for (self.slots) |*slot| switch (slot.state.load(.acquire)) {
                .empty, .hollow => {},
                .making, .idle, .taken, .lent, .held => return true,
            };
            return false;
        }

        /// `acquire` that does not wait: null when every object is lent.
        pub fn tryAcquire(self: *Self) Error!?Lease {
            if (self.closed.load(.seq_cst)) return error.Closed;
            if (self.takeIdle()) |lease| return lease;
            const index = self.free.pop(self.links) orelse return null;
            try self.create(index);
            return self.lend(index);
        }

        /// An idle object that still serves, lent; the others on the way are closed.
        fn takeIdle(self: *Self) ?Lease {
            while (self.popIdle()) |index| {
                if (self.usable(index)) return self.lend(index);
                self.retire(index, .unusable);
            }
            return null;
        }

        /// Gives an object back; one that is not sound, or whose pool is closed, is closed instead.
        pub fn release(self: *Self, lease: Lease) void {
            if (!self.factory.sound(self.factory.context, lease.object)) return self.retire(lease.index, .unusable);
            self.slots[lease.index].idle_since_ns.store(self.clock(), .monotonic);
            self.putIdle(lease.index);
            self.signal(1);
            // `close` may have emptied the idle stack just before the push.
            if (self.closed.load(.seq_cst)) self.closeIdle();
        }

        /// Closes an object that failed instead of giving it back; its place can be taken by a new one.
        pub fn discard(self: *Self, lease: Lease) void {
            self.retire(lease.index, .discarded);
        }

        /// Closes the idle objects past a timeout, then makes objects until `min_idle` are idle.
        pub fn maintain(self: *Self) void {
            if (self.maintaining.swap(true, .acquire)) return;
            defer self.maintaining.store(false, .release);
            const closed = self.expire();
            const opened = self.refill();
            if (closed + opened > 0) logger.trace(module_name, "pool {s} maintain: {d} closed, {d} opened", .{ self.name, closed, opened });
        }

        /// Warns once about each object lent for longer than `lease_timeout_ms` (a leak or a stuck query) and returns how
        /// many were found now. The object stays with its borrower: closing it from outside is not safe.
        pub fn checkLeases(self: *Self) u32 {
            const now = self.clock();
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

        /// `maintain` and `checkLeases`, as a `Periodic` job (`periodic.zig`): `.{ .context = &pool, .run = Pool.lookAfter }`.
        pub fn lookAfter(context: *anyopaque) void {
            const self: *Self = @ptrCast(@alignCast(context));
            self.maintain();
            _ = self.checkLeases();
        }

        pub fn idleCount(self: *const Self) u32 {
            return self.idle_count.load(.monotonic);
        }

        /// Objects alive now, lent or idle.
        pub fn size(self: *const Self) u32 {
            const counts = self.count();
            return counts.idle + counts.lent;
        }

        /// How the pool is now, for a screen that watches it; a snapshot, not exact while others borrow and give back.
        pub const Stats = struct {
            max: u32,
            idle: u32,
            lent: u32,
            /// Borrowers waiting for an object.
            waiting: u32,
            /// `acquire` calls that gave up waiting, since the pool began.
            timeouts: u32,
            /// Objects lent for longer than `lease_timeout_ms`.
            stuck: u32,
        };

        pub fn stats(self: *const Self) Stats {
            const counts = self.count();
            const now = self.clock();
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

        /// The slots found idle and lent; the ones in passing between states are in neither.
        const Counts = struct { idle: u32 = 0, lent: u32 = 0 };

        /// A snapshot, not exact while others borrow and give back.
        fn count(self: *const Self) Counts {
            var counts: Counts = .{};
            for (self.slots) |*slot| switch (slot.state.load(.monotonic)) {
                .empty, .making, .taken, .held, .hollow => {},
                .idle => counts.idle += 1,
                .lent => counts.lent += 1,
            };
            return counts;
        }

        fn create(self: *Self, index: u32) Error!void {
            const state = &self.slots[index].state;
            state.store(.making, .release);
            if (self.fill(index)) return;
            state.store(.empty, .release);
            self.free.push(self.links, index);
            // With no room at the maker the place serves nobody else either: waking the next borrower would only have it
            // refused in turn. Each tries again by itself, and what is lent wakes them as it comes back.
            if (!self.isCrowded()) self.signal(1);
            return error.CreateFailed;
        }

        /// Makes the object of a slot of the caller; false when it cannot be made.
        fn fill(self: *Self, index: u32) bool {
            const object = self.factory.create(self.factory.context) orelse {
                logger.trace(module_name, "pool {s}: cannot create {s}", .{ self.name, self.factory.noun });
                return false;
            };
            const slot = &self.slots[index];
            const now = self.clock();
            slot.object = object;
            slot.created_ns.store(now, .monotonic);
            slot.idle_since_ns.store(now, .monotonic);
            return true;
        }

        fn lend(self: *Self, index: u32) Lease {
            const slot = &self.slots[index];
            slot.lent_since_ns.store(self.clock(), .monotonic);
            slot.reported.store(false, .monotonic);
            slot.state.store(.lent, .release);
            return .{ .index = index, .object = slot.object };
        }

        fn usable(self: *Self, index: u32) bool {
            const slot = &self.slots[index];
            if (self.expired(slot, self.clock(), self.idleCount() >= self.settings.min_idle)) return false;
            return !self.settings.validate_on_acquire or self.factory.valid(self.factory.context, slot.object);
        }

        /// Past its lifetime, or idle past the timeout while other idle objects keep `min_idle` (`spare`): the last
        /// `min_idle` stay open however long they wait, instead of being closed and opened again.
        fn expired(self: *const Self, slot: *const Slot, now: i64, spare: bool) bool {
            return older(now - slot.created_ns.load(.monotonic), self.settings.max_lifetime_ms) or
                (spare and older(now - slot.idle_since_ns.load(.monotonic), self.settings.idle_timeout_ms));
        }

        /// Closes the object of a slot held by the caller and frees the slot for a new one.
        fn retire(self: *Self, index: u32, reason: Reason) void {
            self.empty(index, reason);
            self.slots[index].state.store(.empty, .monotonic);
            self.free.push(self.links, index);
            self.signal(1);
        }

        /// Closes the object of a slot of the caller.
        fn empty(self: *Self, index: u32, reason: Reason) void {
            logger.trace(module_name, "pool {s}: closing {t} {s}", .{ self.name, reason, self.factory.noun });
            self.factory.destroy(self.factory.context, self.slots[index].object);
        }

        fn closeIdle(self: *Self) void {
            while (self.popIdle()) |index| self.retire(index, .idle);
        }

        /// Closes the idle objects that expired, the one idle for longest first, each taken from where it lies: the others
        /// can be borrowed all along.
        fn expire(self: *Self) u32 {
            const now = self.clock();
            var closed: u32 = 0;
            // At most one turn a slot: one that was borrowed and came back meanwhile is not looked for again.
            for (0..self.slots.len) |_| {
                const spare = self.idleCount() > self.settings.min_idle;
                const index = self.stalest(now, spare) orelse break;
                if (comptime builtin.is_test) {
                    if (before_hold) |hook| hook.call(hook.context);
                }
                if (!self.hold(index, .idle)) continue;
                _ = self.idle_count.fetchSub(1, .monotonic);
                // It may have been borrowed, or replaced, between the look and the hold.
                if (!self.expired(&self.slots[index], now, spare)) {
                    self.settle(index, .idle);
                    continue;
                }
                self.empty(index, .expired);
                self.settle(index, .hollow);
                closed += 1;
            }
            return closed;
        }

        /// The idle slot past a timeout that is idle for longest, if any.
        fn stalest(self: *const Self, now: i64, spare: bool) ?u32 {
            var found: ?u32 = null;
            var since: i64 = std.math.maxInt(i64);
            for (self.slots, 0..) |*slot, index| {
                if (slot.state.load(.acquire) != .idle or !self.expired(slot, now, spare)) continue;
                const idle_since = slot.idle_since_ns.load(.monotonic);
                if (idle_since >= since) continue;
                since = idle_since;
                found = @intCast(index);
            }
            return found;
        }

        /// Makes objects until `min_idle` are idle, while there is room: in a free slot, or in one left hollow.
        fn refill(self: *Self) u32 {
            var opened: u32 = 0;
            while (!self.closed.load(.seq_cst) and self.idleCount() < self.settings.min_idle) : (opened += 1) {
                if (self.free.pop(self.links)) |index| {
                    self.create(index) catch break;
                    self.putIdle(index);
                    self.signal(1);
                    continue;
                }
                const index = self.hollow() orelse break;
                if (!self.fill(index)) {
                    self.settle(index, .hollow);
                    break;
                }
                self.settle(index, .idle);
            }
            // `close` may have emptied the idle stack just before the last one was put there.
            if (self.closed.load(.seq_cst)) self.closeIdle();
            return opened;
        }

        /// A hollow slot, now held.
        fn hollow(self: *Self) ?u32 {
            for (0..self.slots.len) |index| {
                if (self.hold(@intCast(index), .hollow)) return @intCast(index);
            }
            return null;
        }

        /// Takes the slot from where it lies in the idle stack, if it is still `from`.
        fn hold(self: *Self, index: u32, from: State) bool {
            return self.turn(index, from, .held);
        }

        /// Ends a `hold`, the slot now `into`: `idle` with an object, `hollow` without. It stays where it was in the idle
        /// stack, or goes back to a stack when it was popped meanwhile.
        fn settle(self: *Self, index: u32, into: State) void {
            if (into == .idle) _ = self.idle_count.fetchAdd(1, .monotonic);
            if (!self.turn(index, .held, into)) {
                self.slots[index].state.store(if (into == .idle) .idle else .empty, .release);
                (if (into == .idle) &self.idle else &self.free).push(self.links, index);
            }
            self.signal(1);
        }

        /// Moves the state of a slot from `from` to `to`; false when it is another.
        fn turn(self: *Self, index: u32, from: State, to: State) bool {
            const state = &self.slots[index].state;
            var seen = state.load(.seq_cst);
            while (seen == from) seen = atomics.swap(State, state, from, to, .seq_cst) orelse return true;
            return false;
        }

        fn putIdle(self: *Self, index: u32) void {
            _ = self.idle_count.fetchAdd(1, .monotonic);
            self.slots[index].state.store(.idle, .release);
            self.idle.push(self.links, index);
        }

        /// An idle object, now of the caller. A hollow slot on the way goes to the free stack; one that is held is left to
        /// `maintain`.
        fn popIdle(self: *Self) ?u32 {
            while (self.idle.pop(self.links)) |index| {
                switch (self.slots[index].state.swap(.taken, .seq_cst)) {
                    .idle => {
                        _ = self.idle_count.fetchSub(1, .monotonic);
                        return index;
                    },
                    .hollow => {
                        self.slots[index].state.store(.empty, .monotonic);
                        self.free.push(self.links, index);
                        self.signal(1);
                    },
                    // Held: `settle` finds it taken.
                    else => {},
                }
            }
            return null;
        }

        /// Moves `epoch` on and wakes up to `wanted` borrowers waiting for a slot: threads and fibers.
        fn signal(self: *Self, wanted: u32) void {
            _ = self.epoch.fetchAdd(1, .seq_cst);
            if (self.waiters.load(.seq_cst) == 0) return;
            self.io.futexWake(u32, &self.epoch.raw, wanted);
            var woken: u32 = 0;
            while (woken < wanted) {
                const sleeper = self.sleepers.pop() orelse return;
                if (sleeper.reactor.cancelTicket(sleeper.ticket)) woken += 1;
            }
        }

        fn sleep(self: *Self, seen: u32, left_ns: i64) void {
            if (comptime fiber_module.supported) {
                if (fiber_module.current()) |fiber| {
                    if (self.park(fiber, seen, left_ns)) return;
                }
            }
            _ = self.waiters.fetchAdd(1, .seq_cst);
            defer _ = self.waiters.fetchSub(1, .seq_cst);
            _ = atomics.waitAtMost(self.io, &self.epoch, seen, left_ns);
        }

        /// Parks the fiber until a slot comes back or `left_ns` passes; false when the reactor will not park it.
        fn park(self: *Self, fiber: *fiber_module.Fiber, seen: u32, left_ns: i64) bool {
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

        fn clock(self: *const Self) i64 {
            return @intCast(std.Io.Clock.awake.now(self.io).nanoseconds);
        }
    };
}

/// Whether `elapsed_ns` is past `limit_ms`; a limit of 0 is no limit.
fn older(elapsed_ns: i64, limit_ms: u32) bool {
    return limit_ms != 0 and elapsed_ns > @as(i64, limit_ms) * nanos_per_milli;
}
