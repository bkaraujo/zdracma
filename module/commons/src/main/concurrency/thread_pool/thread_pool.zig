//! The functions of `ThreadPool`: a fixed set of threads, all started up front and alive until `deinit`, that run the
//! tasks handed to them. Every part of the program that has work to do off its own thread shares it.
//!
//! The queue is a lock-free ring (`ring.zig`) of a fixed size: `submit` never blocks and says `Full` when the pool is
//! behind, so the caller decides whether to wait (`submitWait`), retry later or refuse. A task that would wait for I/O
//! does not wait here: it parks in the `Reactor` (`reactor.zig`), which submits it again when the I/O is ready.
//!
//! Idle threads sleep on a futex over `epoch`, which every submission moves on; `sleepers` lets a submission skip the
//! wake-up call when nobody sleeps. A task runs once for each successful submission; the pool keeps no reference to it
//! afterwards. The pool must not move once `start` was called.
const std = @import("std");
const Allocator = std.mem.Allocator;

const atomics = @import("concurrency/atomics.zig");
const types = @import("concurrency/thread_pool/types.zig");
const logger = @import("logger.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.concurrency.thread_pool";

/// The pool whose thread is the current one, if any: a task that calls `run` there runs inline.
threadlocal var current: ?*const types.ThreadPool = null;

pub fn normalized(self: types.ThreadPoolOptions) types.ThreadPoolOptions {
    var out = self;
    out.size = @max(self.size, 1);
    out.queue = @max(self.queue, 1);
    out.stack_kb = @max(self.stack_kb, types.min_stack_kb);
    out.report_ms = @max(self.report_ms, 1);
    return out;
}

pub fn init(gpa: Allocator, io: std.Io, requested: types.ThreadPoolOptions) Allocator.Error!types.ThreadPool {
    logger.trace(module_name, "thread pool initializing", .{});
    const options = requested.normalized();

    const Ring = @import("concurrency/ring/types.zig").Ring;
    var queue = try Ring(*types.Task).init(gpa, options.queue);
    errdefer queue.deinit(gpa);
    const threads = try gpa.alloc(std.Thread, options.size);
    return .{ .gpa = gpa, .io = io, .options = options, .queue = queue, .threads = threads };
}

/// Starts every thread; on failure the ones started are ended and the pool is closed.
pub fn start(self: *types.ThreadPool) std.Thread.SpawnError!void {
    logger.trace(module_name, "thread pool starting {d} threads", .{self.options.size});
    const config: std.Thread.SpawnConfig = .{ .stack_size = @as(usize, self.options.stack_kb) * 1024 };
    errdefer join(self);
    while (self.started < self.threads.len) : (self.started += 1) {
        self.threads[self.started] = try spawn(config, self);
    }
    logger.debug(module_name, "thread pool started ({d} threads)", .{self.started});
}

/// Refuses new tasks, waits for the ones submitted (reporting them every few seconds), ends the threads and frees.
pub fn deinit(self: *types.ThreadPool) void {
    logger.debug(module_name, "thread pool closing ({d} tasks pending)", .{self.pending.load(.monotonic)});
    join(self);
    self.queue.deinit(self.gpa);
    self.gpa.free(self.threads);
    logger.debug(module_name, "thread pool closed", .{});
}

/// Refuses new tasks from now on; the ones already submitted still run.
pub fn close(self: *types.ThreadPool) void {
    self.closed.store(true, .seq_cst);
    wakeAll(self);
}

/// Queues `task` for the next free thread.
pub fn submit(self: *types.ThreadPool, task: *types.Task) types.SubmitError!void {
    _ = self.pending.fetchAdd(1, .seq_cst);
    if (self.closed.load(.seq_cst)) {
        finished(self);
        return error.Closed;
    }
    if (!self.queue.push(task)) {
        finished(self);
        return error.Full;
    }
    _ = self.epoch.fetchAdd(1, .seq_cst);
    if (self.sleepers.load(.seq_cst) > 0) self.io.futexWake(u32, &self.epoch.raw, 1);
}

/// `submit`, waiting while the queue is full.
pub fn submitWait(self: *types.ThreadPool, task: *types.Task) error{Closed}!void {
    while (true) {
        self.submit(task) catch |err| switch (err) {
            error.Closed => return error.Closed,
            error.Full => {
                atomics.nap(self.io, 1);
                continue;
            },
        };
        return;
    }
}

/// Runs `task` and returns once it finished: on a thread of the pool, or inline when called from one of them (so a
/// task that waits for another cannot fill every thread and wait forever) or once the pool is closed.
pub fn run(self: *types.ThreadPool, task: *types.Task) void {
    if (current == self) return task.run(task);
    var waiter: types.Waiter = .{ .inner = task, .io = self.io };
    self.submitWait(&waiter.task) catch return task.run(task);
    wait(&waiter);
}

/// Whether the current thread is one of this pool's.
pub fn owns(self: *const types.ThreadPool) bool {
    return current == self;
}

pub fn stats(self: *const types.ThreadPool) types.ThreadPool.Stats {
    const threads: u32 = @intCast(self.started);
    const busy = threads -| self.sleepers.load(.monotonic);
    const pending: u32 = @intCast(@min(self.pending.load(.monotonic), std.math.maxInt(u32)));
    return .{ .threads = threads, .busy = busy, .queued = pending -| busy, .queue_capacity = @intCast(self.queue.capacity()) };
}

/// Tasks submitted and not yet finished.
pub fn pendingCount(self: *const types.ThreadPool) usize {
    return self.pending.load(.monotonic);
}

fn join(self: *types.ThreadPool) void {
    self.close();
    drain(self);
    for (self.threads[0..self.started]) |thread| thread.join();
    self.started = 0;
}

/// Waits for the submitted tasks, reporting them every `report_ms`.
fn drain(self: *types.ThreadPool) void {
    const every: i96 = @as(i96, self.options.report_ms) * std.time.ns_per_ms;
    while (true) {
        const seen = self.ended.load(.seq_cst);
        const left = self.pending.load(.seq_cst);
        if (left == 0 or self.started == 0) return;
        if (atomics.waitAtMost(self.io, &self.ended, seen, every)) {
            logger.warn(module_name, "thread pool still waiting for {d} task(s)", .{left});
        }
    }
}

fn finished(self: *types.ThreadPool) void {
    if (self.pending.fetchSub(1, .seq_cst) != 1 or !self.closed.load(.seq_cst)) return;
    wakeAll(self);
    _ = self.ended.fetchAdd(1, .seq_cst);
    self.io.futexWake(u32, &self.ended.raw, std.math.maxInt(u32));
}

fn wakeAll(self: *types.ThreadPool) void {
    _ = self.epoch.fetchAdd(1, .seq_cst);
    self.io.futexWake(u32, &self.epoch.raw, std.math.maxInt(u32));
}

/// Spawning fails only when the system is out of threads or memory.
fn spawn(config: std.Thread.SpawnConfig, pool: *types.ThreadPool) std.Thread.SpawnError!std.Thread {
    return std.Thread.spawn(config, work, .{pool});
}

fn work(self: *types.ThreadPool) void {
    current = self;
    defer current = null;
    while (next(self)) |task| {
        task.run(task);
        finished(self);
    }
}

/// The next task; null once the pool is closed and every task finished.
fn next(self: *types.ThreadPool) ?*types.Task {
    while (true) {
        // Read before looking at the queue: a task pushed after the look moved it on, so `sleep` returns at once.
        const seen = self.epoch.load(.seq_cst);
        if (self.queue.pop()) |task| {
            passOn(self);
            return task;
        }
        if (self.closed.load(.seq_cst) and self.pending.load(.seq_cst) == 0) return null;
        sleep(self, seen);
    }
}

/// Wakes another thread when a task is left: the ring holds back the tasks behind one still being pushed, so the
/// thread their submission woke may have found nothing, and one wake-up is then all there is for both.
fn passOn(self: *types.ThreadPool) void {
    if (self.sleepers.load(.seq_cst) > 0 and self.queue.ready()) self.io.futexWake(u32, &self.epoch.raw, 1);
}

/// Sleeps until `epoch` moves past `seen`, or a spurious wake-up.
fn sleep(self: *types.ThreadPool, seen: u32) void {
    _ = self.sleepers.fetchAdd(1, .seq_cst);
    defer _ = self.sleepers.fetchSub(1, .seq_cst);
    self.io.futexWaitUncancelable(u32, &self.epoch.raw, seen);
}

/// The task of a `Waiter`: runs the one it wraps, then says so.
pub fn finish(task: *types.Task) void {
    const self: *types.Waiter = @fieldParentPtr("task", task);
    self.inner.run(self.inner);
    const io = self.io;
    // `self` lives on the stack of `run`, which may return as soon as this store is seen.
    self.done.store(1, .release);
    io.futexWake(u32, &self.done.raw, 1);
}

fn wait(self: *types.Waiter) void {
    while (self.done.load(.acquire) == 0) self.io.futexWaitUncancelable(u32, &self.done.raw, 0);
}
