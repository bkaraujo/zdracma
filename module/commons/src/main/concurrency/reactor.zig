//! `Reactor`: where a task that would wait for I/O or for time parks, so its thread goes back to the `ThreadPool`.
//!
//! A task `park`s a `Wait` on a file descriptor (until it is readable, or writable with `parkOn`), on a timeout, or
//! both; one thread of the reactor's own, outside the pool, watches them with epoll and submits the task again when the
//! descriptor is ready (`.ready`), the time runs out (`.timeout`), someone `cancel`s it or the reactor closes
//! (`.canceled`). Each successful `park` runs its task exactly once; a task must not touch its `Wait` until it runs, and
//! must tolerate being woken for nothing (a descriptor that says readable and then has nothing to read).
//!
//! A wait may also `reserve` its slot first and `arm` it later: its ticket can then be `cancelTicket`ed before it is
//! armed, and `arm` runs the task at once, so a waker never misses a waiter that has not parked yet.
//!
//! The waits live in a table fixed at `init`. A slot's state is its generation and its phase (`Phase`), so whoever
//! turns an armed slot off by compare-and-swap (an event, a deadline, a cancellation)
//! is the only one that fires it, and an event left from an older wait of the same slot is ignored. The deadlines are
//! found by going through the table when the earliest of them is due: no heap, no lock. Linux only.
const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const linux = std.os.linux;

const atomics = @import("concurrency/atomics.zig");
const Ring = @import("concurrency/ring.zig").Ring;
const thread_pool = @import("concurrency/thread_pool.zig");
pub const Task = thread_pool.Task;
const ThreadPool = thread_pool.ThreadPool;
const logger = @import("logger.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.concurrency";

/// Why a wait ended: its descriptor is ready, its time ran out, or it was canceled (also by the reactor closing).
pub const Outcome = enum(u8) { ready, timeout, canceled };

/// What a wait on a descriptor waits for.
pub const Interest = enum(u8) { readable, writable };

/// What a wait waits for: `fd` (if any) ready for `interest`, or `timeout_ms` (0 is no limit).
pub const Watch = struct {
    fd: ?linux.fd_t = null,
    interest: Interest = .readable,
    timeout_ms: u32 = 0,
};

/// A slot and its generation, from `reserve`: the slot's index << 32 | the generation.
pub const Ticket = u64;

/// A parked task. `task` runs once the wait ends, with `outcome` saying why.
pub const Wait = struct {
    task: Task,
    outcome: Outcome = .canceled,
    /// The slot and generation of the last `park`, for `cancel`.
    ticket: std.atomic.Value(u64) = .init(0),
};

/// The size of the reactor, fixed at `init`.
pub const Options = struct {
    /// Waits parked at once.
    slots: u32 = 1024,
};

/// Why a wait was not parked; its task does not run.
pub const ParkError = error{
    /// The reactor is closing.
    Closed,
    /// Every slot is taken.
    Full,
    /// The descriptor cannot be watched (closed, or a regular file).
    Unwatchable,
};

/// No memory for the tables, or the system gave no epoll set or eventfd.
pub const InitError = Allocator.Error || error{SystemResources};

/// Tests only: the next `withdraw` finds its slot fired by someone else, as when a `cancel` gets there first.
pub var lose_withdraw: bool = false;

/// Tests only: runs once between the registration of a descriptor and the arming of its slot.
pub var before_armed: ?struct { context: *anyopaque, call: *const fn (*anyopaque) void } = null;

/// The deadline of a wait with no time limit: later than any other.
const none: i64 = std.math.maxInt(i64);
/// The epoll data of the reactor's own wake-up descriptor; a wait's is its generation and slot, never all ones.
const wake_marker: u64 = std.math.maxInt(u64);

/// A place in the table of waits. Each `reserve` gives it a new generation, which tells its waits apart.
const Slot = struct {
    /// generation << 3 | phase.
    state: std.atomic.Value(u64) = .init(0),
    deadline_ns: std.atomic.Value(i64) = .init(none),
    /// Written by the parker before arming; read by whoever fires the slot.
    wait: *Wait = undefined,
};

/// `dropped`: reserved, then canceled before it was armed. `early`: its descriptor, already in the epoll set, was ready
/// before it was armed.
const Phase = enum(u3) { idle, armed, reserved, dropped, early };

fn stateOf(generation: u32, phase: Phase) u64 {
    return @as(u64, generation) << 3 | @intFromEnum(phase);
}

fn phaseOf(state: u64) Phase {
    return @enumFromInt(@as(u3, @truncate(state)));
}

fn generationOf(state: u64) u32 {
    return @truncate(state >> 3);
}

/// The table of waits and the thread that watches them; the tasks run on `pool`. Must not move once started.
pub const Reactor = struct {
    gpa: Allocator,
    io: std.Io,
    pool: *ThreadPool,
    epoll: linux.fd_t,
    /// An eventfd in the epoll set: written to wake the thread (an earlier deadline, a task to resubmit, closing).
    waker: linux.fd_t,
    slots: []Slot,
    free: Ring(u32),
    /// Tasks fired while the pool was full; the thread submits them again.
    postponed: Ring(*Task),
    /// The task the thread could not resubmit yet, tried before the others.
    held: ?*Task = null,
    /// The earliest deadline of the armed slots, or later (a fired slot leaves its deadline here).
    next_deadline: std.atomic.Value(i64) = .init(none),
    closed: std.atomic.Value(bool) = .init(false),
    thread: ?std.Thread = null,

    pub fn init(gpa: Allocator, io: std.Io, pool: *ThreadPool, options: Options) InitError!Reactor {
        logger.trace(module_name, "reactor initializing with {d} slots", .{options.slots});
        const count = @max(options.slots, 1);
        const slots = try gpa.alloc(Slot, count);
        errdefer gpa.free(slots);
        @memset(slots, .{});
        var free = try Ring(u32).init(gpa, count);
        errdefer free.deinit(gpa);
        for (0..count) |index| _ = free.push(@intCast(index));
        var postponed = try Ring(*Task).init(gpa, count);
        errdefer postponed.deinit(gpa);
        const descriptors = try openDescriptors();
        return .{
            .gpa = gpa,
            .io = io,
            .pool = pool,
            .epoll = descriptors[0],
            .waker = descriptors[1],
            .slots = slots,
            .free = free,
            .postponed = postponed,
        };
    }

    pub fn start(self: *Reactor) std.Thread.SpawnError!void {
        logger.trace(module_name, "reactor starting", .{});
        self.thread = try std.Thread.spawn(.{ .stack_size = thread_pool.min_stack_kb * 1024 }, loop, .{self});
        logger.debug(module_name, "reactor started ({d} slots)", .{self.slots.len});
    }

    /// Cancels every wait (their tasks run, with `.canceled`), ends the thread and frees. The pool must still be open.
    pub fn deinit(self: *Reactor) void {
        logger.debug(module_name, "reactor closing ({d} waits)", .{self.parked()});
        self.closed.store(true, .seq_cst);
        if (self.thread) |thread| {
            self.wake();
            thread.join();
        } else self.finish();
        _ = linux.close(self.waker);
        _ = linux.close(self.epoll);
        self.postponed.deinit(self.gpa);
        self.free.deinit(self.gpa);
        self.gpa.free(self.slots);
        logger.debug(module_name, "reactor closed", .{});
    }

    /// Parks `wait` until `fd` is readable (if given) or `timeout_ms` passes (0 is no limit). On success its task runs
    /// exactly once; on error it does not run.
    pub fn park(self: *Reactor, wait: *Wait, fd: ?linux.fd_t, timeout_ms: u32) ParkError!void {
        return self.parkOn(wait, fd, .readable, timeout_ms);
    }

    /// `park`, for `fd` ready to be read or written as `interest` says.
    pub fn parkOn(self: *Reactor, wait: *Wait, fd: ?linux.fd_t, interest: Interest, timeout_ms: u32) ParkError!void {
        return self.arm(try self.reserve(), wait, .{ .fd = fd, .interest = interest, .timeout_ms = timeout_ms });
    }

    /// Takes a slot for a wait that `arm` parks later; its ticket can be canceled before then. Every reserved ticket
    /// must be armed.
    pub fn reserve(self: *Reactor) ParkError!Ticket {
        const index = self.free.pop() orelse return error.Full;
        const slot = &self.slots[index];
        const generation = generationOf(slot.state.load(.monotonic)) +% 1;
        slot.state.store(stateOf(generation, .reserved), .seq_cst);
        return @as(u64, index) << 32 | generation;
    }

    /// Parks `wait` on the slot of `ticket` as `watch` says. A ticket canceled since `reserve` runs the task now, with
    /// `.canceled`. On success the task runs exactly once; on error it does not run.
    pub fn arm(self: *Reactor, ticket: Ticket, wait: *Wait, watch: Watch) ParkError!void {
        const index: u32 = @truncate(ticket >> 32);
        const generation: u32 = @truncate(ticket);
        const slot = &self.slots[index];
        const timeout_ms = watch.timeout_ms;
        const deadline = if (timeout_ms == 0) none else self.clock() + @as(i64, timeout_ms) * std.time.ns_per_ms;
        slot.wait = wait;
        slot.deadline_ns.store(deadline, .monotonic);
        wait.ticket.store(ticket, .monotonic);
        // Before the slot is armed: once it is, the wait may end, its task park the same descriptor again (or close it) and
        // a late registration would undo the new one.
        if (watch.fd) |fd| {
            register(self.epoll, fd, watch.interest, index, generation) catch |err| {
                slot.state.store(stateOf(generation, .idle), .seq_cst);
                _ = self.free.push(index);
                return err;
            };
        }
        if (comptime builtin.is_test) {
            if (before_armed) |hook| {
                before_armed = null;
                hook.call(hook.context);
            }
        }
        if (atomics.swapStrong(u64, &slot.state, stateOf(generation, .reserved), stateOf(generation, .armed), .seq_cst)) |found| {
            slot.state.store(stateOf(generation, .idle), .seq_cst);
            return self.end(index, wait, if (phaseOf(found) == .early) .ready else .canceled);
        }
        if (self.lower(deadline)) self.wake();
        // A closing reactor refuses; `deinit` may have gone through the table before this slot was armed.
        if (self.closed.load(.seq_cst)) return self.withdraw(index, generation, error.Closed);
    }

    /// Ends the wait now, with `.canceled`, if it is still parked; false when it already ended.
    pub fn cancel(self: *Reactor, wait: *Wait) bool {
        return self.cancelTicket(wait.ticket.load(.monotonic));
    }

    /// Ends the wait of `ticket` with `.canceled`: now if it is armed, as soon as it is if it is only reserved; false
    /// when it already ended (or the ticket is an older one of its slot).
    pub fn cancelTicket(self: *Reactor, ticket: Ticket) bool {
        const index: u32 = @truncate(ticket >> 32);
        const generation: u32 = @truncate(ticket);
        const slot = &self.slots[index];
        var state = slot.state.load(.seq_cst);
        while (true) {
            if (state == stateOf(generation, .armed)) return self.fire(index, generation, .canceled);
            if (state != stateOf(generation, .reserved)) return false;
            state = atomics.swap(u64, &slot.state, state, stateOf(generation, .dropped), .seq_cst) orelse return true;
        }
    }

    /// Waits parked now.
    pub fn parked(self: *const Reactor) usize {
        var count: usize = 0;
        for (self.slots) |*slot| count += @intFromBool(phaseOf(slot.state.load(.monotonic)) == .armed);
        return count;
    }

    /// Takes back a slot armed by `park`, unless it fired meanwhile: then its task runs and `park` succeeded.
    fn withdraw(self: *Reactor, index: u32, generation: u32, err: ParkError) ParkError!void {
        if (comptime builtin.is_test) {
            if (lose_withdraw) {
                lose_withdraw = false;
                _ = self.fire(index, generation, .canceled);
            }
        }
        const slot = &self.slots[index];
        if (atomics.swapStrong(u64, &slot.state, stateOf(generation, .armed), stateOf(generation, .idle), .acq_rel) != null) return;
        _ = self.free.push(index);
        return err;
    }

    /// Turns the slot off if it is still armed with `generation`, then runs its task through the pool.
    fn fire(self: *Reactor, index: u32, generation: u32, outcome: Outcome) bool {
        const slot = &self.slots[index];
        if (atomics.swapStrong(u64, &slot.state, stateOf(generation, .armed), stateOf(generation, .idle), .acq_rel) != null) {
            return false;
        }
        self.end(index, slot.wait, outcome);
        return true;
    }

    /// Frees the slot, turned off by the caller, and runs the task of its wait through the pool.
    fn end(self: *Reactor, index: u32, wait: *Wait, outcome: Outcome) void {
        _ = self.free.push(index);
        wait.outcome = outcome;
        self.dispatch(&wait.task);
    }

    fn dispatch(self: *Reactor, task: *Task) void {
        self.pool.submit(task) catch |err| switch (err) {
            error.Closed => task.run(task),
            error.Full => self.postpone(task),
        };
    }

    /// Leaves the task to the thread, which submits it once the pool has room; waits for room when even that is full.
    fn postpone(self: *Reactor, task: *Task) void {
        if (!self.postponed.push(task)) return self.hand(task);
        self.wake();
        // A closing reactor may have looked at them for the last time just before.
        if (self.closed.load(.seq_cst)) self.handPostponed();
    }

    fn handPostponed(self: *Reactor) void {
        while (self.postponed.pop()) |task| self.hand(task);
    }

    /// Submits `task`, waiting for room; runs it here once the pool has closed.
    // coverage: off
    fn hand(self: *Reactor, task: *Task) void {
        self.pool.submitWait(task) catch task.run(task);
    }

    /// Lowers the earliest deadline to `deadline`; true when it did.
    fn lower(self: *Reactor, deadline: i64) bool {
        return atomics.lower(&self.next_deadline, deadline);
    }

    fn loop(self: *Reactor) void {
        var events: [64]linux.epoll_event = undefined;
        while (!self.closed.load(.seq_cst)) {
            const timeout = self.tick();
            for (waitEvents(self.epoll, &events, timeout)) |event| self.deliver(event.data.u64);
        }
        self.finish();
    }

    /// Resubmits what waits for the pool and fires the waits past their deadline; the time to wait for events, in ms.
    fn tick(self: *Reactor) i32 {
        self.resubmit();
        const now = self.clock();
        if (now >= self.next_deadline.load(.seq_cst)) self.expire(now);
        if (self.held != null) return 1;
        return untilDeadline(self.next_deadline.load(.seq_cst), now);
    }

    fn deliver(self: *Reactor, data: u64) void {
        if (data == wake_marker) return self.drainWaker();
        const index: u32 = @truncate(data);
        const generation: u32 = @truncate(data >> 32);
        const slot = &self.slots[index];
        var state = slot.state.load(.seq_cst);
        while (state == stateOf(generation, .reserved)) {
            // Not armed yet: `arm` finds it ready.
            state = atomics.swap(u64, &slot.state, state, stateOf(generation, .early), .seq_cst) orelse return;
        }
        // Nothing for an event left from an older wait.
        _ = self.fire(index, generation, .ready);
    }

    fn resubmit(self: *Reactor) void {
        while (self.held orelse self.postponed.pop()) |task| {
            self.held = task;
            self.pool.submit(task) catch |err| switch (err) {
                error.Closed => task.run(task),
                error.Full => return,
            };
            self.held = null;
        }
    }

    fn expire(self: *Reactor, now: i64) void {
        self.next_deadline.store(none, .seq_cst);
        for (self.slots, 0..) |*slot, index| {
            const state = slot.state.load(.seq_cst);
            if (phaseOf(state) != .armed) continue;
            const deadline = slot.deadline_ns.load(.monotonic);
            if (deadline > now) {
                _ = self.lower(deadline);
                continue;
            }
            _ = self.fire(@intCast(index), generationOf(state), .timeout);
        }
    }

    /// After closing: cancels what is still parked and submits what waits for the pool.
    fn finish(self: *Reactor) void {
        for (self.slots, 0..) |*slot, index| {
            const state = slot.state.load(.seq_cst);
            if (phaseOf(state) == .armed) _ = self.fire(@intCast(index), generationOf(state), .canceled);
        }
        if (self.held) |task| self.hand(task);
        self.held = null;
        self.handPostponed();
    }

    fn wake(self: *Reactor) void {
        const one: u64 = 1;
        _ = linux.write(self.waker, std.mem.asBytes(&one), @sizeOf(u64));
    }

    fn drainWaker(self: *Reactor) void {
        var count: u64 = 0;
        _ = linux.read(self.waker, std.mem.asBytes(&count), @sizeOf(u64));
    }

    fn clock(self: *const Reactor) i64 {
        return @intCast(std.Io.Clock.awake.now(self.io).nanoseconds);
    }
};

/// Milliseconds from `now` to `deadline`, rounded up, for epoll; -1 when there is none.
pub fn untilDeadline(deadline: i64, now: i64) i32 {
    if (deadline == none) return -1;
    const left = @max(deadline - now, 0);
    const ms = @divTrunc(left, std.time.ns_per_ms) + @intFromBool(@rem(left, std.time.ns_per_ms) != 0);
    return std.math.cast(i32, ms) orelse std.math.maxInt(i32);
}

/// The events ready within `timeout_ms`; none when the wait was interrupted.
// coverage: off
fn waitEvents(epoll: linux.fd_t, events: []linux.epoll_event, timeout_ms: i32) []linux.epoll_event {
    const result = linux.epoll_wait(epoll, events.ptr, @intCast(events.len), timeout_ms);
    if (linux.errno(result) != .SUCCESS) return events[0..0];
    return events[0..result];
}

/// The epoll set and the eventfd that wakes it, already in the set.
// coverage: off
fn openDescriptors() error{SystemResources}![2]linux.fd_t {
    const epoll = linux.epoll_create1(linux.EPOLL.CLOEXEC);
    if (linux.errno(epoll) != .SUCCESS) return error.SystemResources;
    const waker = linux.eventfd(0, linux.EFD.CLOEXEC | linux.EFD.NONBLOCK);
    if (linux.errno(waker) != .SUCCESS) {
        _ = linux.close(@intCast(epoll));
        return error.SystemResources;
    }
    var event = linux.epoll_event{ .events = linux.EPOLL.IN, .data = .{ .u64 = wake_marker } };
    if (linux.errno(linux.epoll_ctl(@intCast(epoll), linux.EPOLL.CTL_ADD, @intCast(waker), &event)) != .SUCCESS) {
        _ = linux.close(@intCast(waker));
        _ = linux.close(@intCast(epoll));
        return error.SystemResources;
    }
    return .{ @intCast(epoll), @intCast(waker) };
}

/// Arms `fd` for one event of `interest` carrying the slot and its generation: changes the registration left by an
/// earlier wait, or adds the descriptor the first time.
// coverage: off
fn register(epoll: linux.fd_t, fd: linux.fd_t, interest: Interest, index: u32, generation: u32) error{Unwatchable}!void {
    const events: u32 = switch (interest) {
        .readable => linux.EPOLL.IN | linux.EPOLL.RDHUP,
        .writable => linux.EPOLL.OUT,
    };
    var event = linux.epoll_event{
        .events = events | linux.EPOLL.ONESHOT,
        .data = .{ .u64 = @as(u64, generation) << 32 | index },
    };
    switch (linux.errno(linux.epoll_ctl(epoll, linux.EPOLL.CTL_MOD, fd, &event))) {
        .SUCCESS => return,
        .NOENT => {},
        else => return error.Unwatchable,
    }
    if (linux.errno(linux.epoll_ctl(epoll, linux.EPOLL.CTL_ADD, fd, &event)) != .SUCCESS) return error.Unwatchable;
}
