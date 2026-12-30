//! The functions of `Reactor`: where a task that would wait for I/O or for time parks, so its thread goes back to the
//! `ThreadPool`.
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
const calls = @import("concurrency/reactor/epoll.zig");
const types = @import("concurrency/reactor/types.zig");
const threads = @import("concurrency/thread_pool/types.zig");
const logger = @import("logger.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.concurrency.reactor";

/// Tests only: the next `withdraw` finds its slot fired by someone else, as when a `cancel` gets there first.
pub var lose_withdraw: bool = false;

/// Tests only: runs once between the registration of a descriptor and the arming of its slot.
pub var before_armed: ?struct { context: *anyopaque, call: *const fn (*anyopaque) void } = null;

fn stateOf(generation: u32, phase: types.Phase) u64 {
    return @as(u64, generation) << 3 | @intFromEnum(phase);
}

fn phaseOf(state: u64) types.Phase {
    return @enumFromInt(@as(u3, @truncate(state)));
}

fn generationOf(state: u64) u32 {
    return @truncate(state >> 3);
}

pub fn init(gpa: Allocator, io: std.Io, pool: *threads.ThreadPool, options: types.ReactorOptions) types.ReactorError!types.Reactor {
    logger.trace(module_name, "reactor initializing with {d} slots", .{options.slots});
    const count = @max(options.slots, 1);
    const slots = try gpa.alloc(types.Slot, count);
    errdefer gpa.free(slots);
    @memset(slots, .{});

    const Ring = @import("concurrency/ring/types.zig").Ring;
    var free = try Ring(u32).init(gpa, count);
    errdefer free.deinit(gpa);
    for (0..count) |index| _ = free.push(@intCast(index));
    var postponed = try Ring(*threads.Task).init(gpa, count);
    errdefer postponed.deinit(gpa);
    const descriptors = try calls.openDescriptors();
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

pub fn start(self: *types.Reactor) std.Thread.SpawnError!void {
    logger.trace(module_name, "reactor starting", .{});
    self.thread = try std.Thread.spawn(.{ .stack_size = threads.min_stack_kb * 1024 }, loop, .{self});
    logger.debug(module_name, "reactor started ({d} slots)", .{self.slots.len});
}

/// Cancels every wait (their tasks run, with `.canceled`), ends the thread and frees. The pool must still be open.
pub fn deinit(self: *types.Reactor) void {
    logger.debug(module_name, "reactor closing ({d} waits)", .{self.parked()});
    self.closed.store(true, .seq_cst);
    if (self.thread) |thread| {
        wake(self);
        thread.join();
    } else finish(self);
    _ = linux.close(self.waker);
    _ = linux.close(self.epoll);
    self.postponed.deinit(self.gpa);
    self.free.deinit(self.gpa);
    self.gpa.free(self.slots);
    logger.debug(module_name, "reactor closed", .{});
}

/// Parks `wait` until `fd` is readable (if given) or `timeout_ms` passes (0 is no limit). On success its task runs
/// exactly once; on error it does not run.
pub fn park(self: *types.Reactor, wait: *types.Wait, fd: ?linux.fd_t, timeout_ms: u32) types.ParkError!void {
    return self.parkOn(wait, fd, .readable, timeout_ms);
}

/// `park`, for `fd` ready to be read or written as `interest` says.
pub fn parkOn(self: *types.Reactor, wait: *types.Wait, fd: ?linux.fd_t, interest: types.Interest, timeout_ms: u32) types.ParkError!void {
    return self.arm(try self.reserve(), wait, .{ .fd = fd, .interest = interest, .timeout_ms = timeout_ms });
}

/// Takes a slot for a wait that `arm` parks later; its ticket can be canceled before then. Every reserved ticket
/// must be armed.
pub fn reserve(self: *types.Reactor) types.ParkError!types.Ticket {
    const index = self.free.pop() orelse return error.Full;
    const slot = &self.slots[index];
    const generation = generationOf(slot.state.load(.monotonic)) +% 1;
    slot.state.store(stateOf(generation, .reserved), .seq_cst);
    return @as(u64, index) << 32 | generation;
}

/// Parks `wait` on the slot of `ticket` as `watch` says. A ticket canceled since `reserve` runs the task now, with
/// `.canceled`. On success the task runs exactly once; on error it does not run.
pub fn arm(self: *types.Reactor, ticket: types.Ticket, wait: *types.Wait, watch: types.Watch) types.ParkError!void {
    const index: u32 = @truncate(ticket >> 32);
    const generation: u32 = @truncate(ticket);
    const slot = &self.slots[index];
    const timeout_ms = watch.timeout_ms;
    const deadline = if (timeout_ms == 0) types.no_deadline else clock(self) + @as(i64, timeout_ms) * std.time.ns_per_ms;
    slot.wait = wait;
    slot.deadline_ns.store(deadline, .monotonic);
    wait.ticket.store(ticket, .monotonic);
    // Before the slot is armed: once it is, the wait may end, its task park the same descriptor again (or close it) and
    // a late registration would undo the new one.
    if (watch.fd) |fd| {
        calls.register(self.epoll, fd, watch.interest, index, generation) catch |err| {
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
        return end(self, index, wait, if (phaseOf(found) == .early) .ready else .canceled);
    }
    if (lower(self, deadline)) wake(self);
    // A closing reactor refuses; `deinit` may have gone through the table before this slot was armed.
    if (self.closed.load(.seq_cst)) return withdraw(self, index, generation, error.Closed);
}

/// Ends the wait now, with `.canceled`, if it is still parked; false when it already ended.
pub fn cancel(self: *types.Reactor, wait: *types.Wait) bool {
    return self.cancelTicket(wait.ticket.load(.monotonic));
}

/// Ends the wait of `ticket` with `.canceled`: now if it is armed, as soon as it is if it is only reserved; false
/// when it already ended (or the ticket is an older one of its slot).
pub fn cancelTicket(self: *types.Reactor, ticket: types.Ticket) bool {
    const index: u32 = @truncate(ticket >> 32);
    const generation: u32 = @truncate(ticket);
    const slot = &self.slots[index];
    var state = slot.state.load(.seq_cst);
    while (true) {
        if (state == stateOf(generation, .armed)) return fire(self, index, generation, .canceled);
        if (state != stateOf(generation, .reserved)) return false;
        state = atomics.swap(u64, &slot.state, state, stateOf(generation, .dropped), .seq_cst) orelse return true;
    }
}

/// Waits parked now.
pub fn parked(self: *const types.Reactor) usize {
    var count: usize = 0;
    for (self.slots) |*slot| count += @intFromBool(phaseOf(slot.state.load(.monotonic)) == .armed);
    return count;
}

/// Takes back a slot armed by `park`, unless it fired meanwhile: then its task runs and `park` succeeded.
fn withdraw(self: *types.Reactor, index: u32, generation: u32, err: types.ParkError) types.ParkError!void {
    if (comptime builtin.is_test) {
        if (lose_withdraw) {
            lose_withdraw = false;
            _ = fire(self, index, generation, .canceled);
        }
    }
    const slot = &self.slots[index];
    if (atomics.swapStrong(u64, &slot.state, stateOf(generation, .armed), stateOf(generation, .idle), .acq_rel) != null) return;
    _ = self.free.push(index);
    return err;
}

/// Turns the slot off if it is still armed with `generation`, then runs its task through the pool.
fn fire(self: *types.Reactor, index: u32, generation: u32, outcome: types.Outcome) bool {
    const slot = &self.slots[index];
    if (atomics.swapStrong(u64, &slot.state, stateOf(generation, .armed), stateOf(generation, .idle), .acq_rel) != null) {
        return false;
    }
    end(self, index, slot.wait, outcome);
    return true;
}

/// Frees the slot, turned off by the caller, and runs the task of its wait through the pool.
fn end(self: *types.Reactor, index: u32, wait: *types.Wait, outcome: types.Outcome) void {
    _ = self.free.push(index);
    wait.outcome = outcome;
    dispatch(self, &wait.task);
}

fn dispatch(self: *types.Reactor, task: *threads.Task) void {
    self.pool.submit(task) catch |err| switch (err) {
        error.Closed => task.run(task),
        error.Full => postpone(self, task),
    };
}

/// Leaves the task to the thread, which submits it once the pool has room; waits for room when even that is full.
fn postpone(self: *types.Reactor, task: *threads.Task) void {
    if (!self.postponed.push(task)) return hand(self, task);
    wake(self);
    // A closing reactor may have looked at them for the last time just before.
    if (self.closed.load(.seq_cst)) handPostponed(self);
}

fn handPostponed(self: *types.Reactor) void {
    while (self.postponed.pop()) |task| hand(self, task);
}

/// Submits `task`, waiting for room; runs it here once the pool has closed.
// coverage: off
fn hand(self: *types.Reactor, task: *threads.Task) void {
    self.pool.submitWait(task) catch task.run(task);
}

/// Lowers the earliest deadline to `deadline`; true when it did.
fn lower(self: *types.Reactor, deadline: i64) bool {
    return atomics.lower(&self.next_deadline, deadline);
}

fn loop(self: *types.Reactor) void {
    var events: [64]linux.epoll_event = undefined;
    while (!self.closed.load(.seq_cst)) {
        const timeout = tick(self);
        for (calls.waitEvents(self.epoll, &events, timeout)) |event| deliver(self, event.data.u64);
    }
    finish(self);
}

/// Resubmits what waits for the pool and fires the waits past their deadline; the time to wait for events, in ms.
fn tick(self: *types.Reactor) i32 {
    resubmit(self);
    const now = clock(self);
    if (now >= self.next_deadline.load(.seq_cst)) expire(self, now);
    if (self.held != null) return 1;
    return untilDeadline(self.next_deadline.load(.seq_cst), now);
}

fn deliver(self: *types.Reactor, data: u64) void {
    if (data == types.wake_marker) return drainWaker(self);
    const index: u32 = @truncate(data);
    const generation: u32 = @truncate(data >> 32);
    const slot = &self.slots[index];
    var state = slot.state.load(.seq_cst);
    while (state == stateOf(generation, .reserved)) {
        // Not armed yet: `arm` finds it ready.
        state = atomics.swap(u64, &slot.state, state, stateOf(generation, .early), .seq_cst) orelse return;
    }
    // Nothing for an event left from an older wait.
    _ = fire(self, index, generation, .ready);
}

fn resubmit(self: *types.Reactor) void {
    while (self.held orelse self.postponed.pop()) |task| {
        self.held = task;
        self.pool.submit(task) catch |err| switch (err) {
            error.Closed => task.run(task),
            error.Full => return,
        };
        self.held = null;
    }
}

fn expire(self: *types.Reactor, now: i64) void {
    self.next_deadline.store(types.no_deadline, .seq_cst);
    for (self.slots, 0..) |*slot, index| {
        const state = slot.state.load(.seq_cst);
        if (phaseOf(state) != .armed) continue;
        const deadline = slot.deadline_ns.load(.monotonic);
        if (deadline > now) {
            _ = lower(self, deadline);
            continue;
        }
        _ = fire(self, @intCast(index), generationOf(state), .timeout);
    }
}

/// After closing: cancels what is still parked and submits what waits for the pool.
fn finish(self: *types.Reactor) void {
    for (self.slots, 0..) |*slot, index| {
        const state = slot.state.load(.seq_cst);
        if (phaseOf(state) == .armed) _ = fire(self, @intCast(index), generationOf(state), .canceled);
    }
    if (self.held) |task| hand(self, task);
    self.held = null;
    handPostponed(self);
}

fn wake(self: *types.Reactor) void {
    const one: u64 = 1;
    _ = linux.write(self.waker, std.mem.asBytes(&one), @sizeOf(u64));
}

fn drainWaker(self: *types.Reactor) void {
    var count: u64 = 0;
    _ = linux.read(self.waker, std.mem.asBytes(&count), @sizeOf(u64));
}

fn clock(self: *const types.Reactor) i64 {
    return @intCast(std.Io.Clock.awake.now(self.io).nanoseconds);
}

/// Milliseconds from `now` to `deadline`, rounded up, for epoll; -1 when there is none.
pub fn untilDeadline(deadline: i64, now: i64) i32 {
    if (deadline == types.no_deadline) return -1;
    const left = @max(deadline - now, 0);
    const ms = @divTrunc(left, std.time.ns_per_ms) + @intFromBool(@rem(left, std.time.ns_per_ms) != 0);
    return std.math.cast(i32, ms) orelse std.math.maxInt(i32);
}
