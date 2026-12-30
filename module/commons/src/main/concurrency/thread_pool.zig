//! `ThreadPool`: a fixed set of threads, all started up front and alive until `deinit`, that run the tasks handed to
//! them. Every part of the program that has work to do off its own thread shares it.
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
const Ring = @import("concurrency/ring.zig").Ring;
const logger = @import("logger.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.concurrency";

/// The smallest stack of a thread here: safe builds keep a 256 KiB signal stack in each thread's TLS, and glibc refuses
/// a thread whose stack does not hold its TLS.
pub const min_stack_kb = 1024;

/// The work: embed it in your own struct and get back to it with `@fieldParentPtr`.
pub const Task = struct {
    run: *const fn (task: *Task) void,
};

/// The size of a pool; `normalized` raises the values too low to work.
pub const Options = struct {
    /// Threads; at least one.
    size: u16 = 10,
    /// Tasks waiting for a thread; rounded up to a power of two.
    queue: u32 = 256,
    /// Stack of each thread, in KiB; at least `min_stack_kb`.
    stack_kb: u32 = 1024,
    /// How often `deinit` reports the tasks it is still waiting for.
    report_ms: u32 = 5000,

    pub fn normalized(self: Options) Options {
        var out = self;
        out.size = @max(self.size, 1);
        out.queue = @max(self.queue, 1);
        out.stack_kb = @max(self.stack_kb, min_stack_kb);
        out.report_ms = @max(self.report_ms, 1);
        return out;
    }
};

/// Why a task was not queued, and so will not run: the pool closed, or its queue has no room now.
pub const SubmitError = error{ Closed, Full };

/// The pool whose thread is the current one, if any: a task that calls `run` there runs inline.
threadlocal var current: ?*const ThreadPool = null;

/// The threads and the queue they take tasks from; no task runs on them before `start`.
pub const ThreadPool = struct {
    gpa: Allocator,
    io: std.Io,
    options: Options,
    queue: Ring(*Task),
    threads: []std.Thread,
    started: usize = 0,
    /// Moves on with every submission and at `close`; idle threads sleep while it does not.
    epoch: std.atomic.Value(u32) = .init(0),
    sleepers: std.atomic.Value(u32) = .init(0),
    closed: std.atomic.Value(bool) = .init(false),
    /// Tasks submitted and not yet finished; the threads end once the pool is closed and this is 0.
    pending: std.atomic.Value(usize) = .init(0),
    /// Moves on when the last task of a closed pool finishes, for `drain`: on `epoch` it would take the wake of a thread.
    ended: std.atomic.Value(u32) = .init(0),

    pub fn init(gpa: Allocator, io: std.Io, requested: Options) Allocator.Error!ThreadPool {
        logger.trace(module_name, "thread pool initializing", .{});
        const options = requested.normalized();
        var queue = try Ring(*Task).init(gpa, options.queue);
        errdefer queue.deinit(gpa);
        const threads = try gpa.alloc(std.Thread, options.size);
        return .{ .gpa = gpa, .io = io, .options = options, .queue = queue, .threads = threads };
    }

    /// Starts every thread; on failure the ones started are ended and the pool is closed.
    pub fn start(self: *ThreadPool) std.Thread.SpawnError!void {
        logger.trace(module_name, "thread pool starting {d} threads", .{self.options.size});
        const config: std.Thread.SpawnConfig = .{ .stack_size = @as(usize, self.options.stack_kb) * 1024 };
        errdefer self.join();
        while (self.started < self.threads.len) : (self.started += 1) {
            self.threads[self.started] = try spawn(config, self);
        }
        logger.debug(module_name, "thread pool started ({d} threads)", .{self.started});
    }

    /// Refuses new tasks, waits for the ones submitted (reporting them every few seconds), ends the threads and frees.
    pub fn deinit(self: *ThreadPool) void {
        logger.debug(module_name, "thread pool closing ({d} tasks pending)", .{self.pending.load(.monotonic)});
        self.join();
        self.queue.deinit(self.gpa);
        self.gpa.free(self.threads);
        logger.debug(module_name, "thread pool closed", .{});
    }

    /// Refuses new tasks from now on; the ones already submitted still run.
    pub fn close(self: *ThreadPool) void {
        self.closed.store(true, .seq_cst);
        self.wakeAll();
    }

    /// Queues `task` for the next free thread.
    pub fn submit(self: *ThreadPool, task: *Task) SubmitError!void {
        _ = self.pending.fetchAdd(1, .seq_cst);
        if (self.closed.load(.seq_cst)) {
            self.finished();
            return error.Closed;
        }
        if (!self.queue.push(task)) {
            self.finished();
            return error.Full;
        }
        _ = self.epoch.fetchAdd(1, .seq_cst);
        if (self.sleepers.load(.seq_cst) > 0) self.io.futexWake(u32, &self.epoch.raw, 1);
    }

    /// `submit`, waiting while the queue is full.
    pub fn submitWait(self: *ThreadPool, task: *Task) error{Closed}!void {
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
    pub fn run(self: *ThreadPool, task: *Task) void {
        if (current == self) return task.run(task);
        var waiter: Waiter = .{ .inner = task, .io = self.io };
        self.submitWait(&waiter.task) catch return task.run(task);
        waiter.wait();
    }

    /// Whether the current thread is one of this pool's.
    pub fn owns(self: *const ThreadPool) bool {
        return current == self;
    }

    /// How the pool is now, for a screen that watches it; a snapshot, not exact while tasks come and go.
    pub const Stats = struct {
        threads: u32,
        /// Threads running a task (those not asleep waiting for one).
        busy: u32,
        /// Tasks waiting for a thread.
        queued: u32,
        queue_capacity: u32,
    };

    pub fn stats(self: *const ThreadPool) Stats {
        const threads: u32 = @intCast(self.started);
        const busy = threads -| self.sleepers.load(.monotonic);
        const pending: u32 = @intCast(@min(self.pending.load(.monotonic), std.math.maxInt(u32)));
        return .{ .threads = threads, .busy = busy, .queued = pending -| busy, .queue_capacity = @intCast(self.queue.capacity()) };
    }

    /// Tasks submitted and not yet finished.
    pub fn pendingCount(self: *const ThreadPool) usize {
        return self.pending.load(.monotonic);
    }

    fn join(self: *ThreadPool) void {
        self.close();
        self.drain();
        for (self.threads[0..self.started]) |thread| thread.join();
        self.started = 0;
    }

    /// Waits for the submitted tasks, reporting them every `report_ms`.
    fn drain(self: *ThreadPool) void {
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

    fn finished(self: *ThreadPool) void {
        if (self.pending.fetchSub(1, .seq_cst) != 1 or !self.closed.load(.seq_cst)) return;
        self.wakeAll();
        _ = self.ended.fetchAdd(1, .seq_cst);
        self.io.futexWake(u32, &self.ended.raw, std.math.maxInt(u32));
    }

    fn wakeAll(self: *ThreadPool) void {
        _ = self.epoch.fetchAdd(1, .seq_cst);
        self.io.futexWake(u32, &self.epoch.raw, std.math.maxInt(u32));
    }

    fn work(self: *ThreadPool) void {
        current = self;
        defer current = null;
        while (self.next()) |task| {
            task.run(task);
            self.finished();
        }
    }

    /// The next task; null once the pool is closed and every task finished.
    fn next(self: *ThreadPool) ?*Task {
        while (true) {
            // Read before looking at the queue: a task pushed after the look moved it on, so `sleep` returns at once.
            const seen = self.epoch.load(.seq_cst);
            if (self.queue.pop()) |task| {
                self.passOn();
                return task;
            }
            if (self.closed.load(.seq_cst) and self.pending.load(.seq_cst) == 0) return null;
            self.sleep(seen);
        }
    }

    /// Wakes another thread when a task is left: the ring holds back the tasks behind one still being pushed, so the
    /// thread their submission woke may have found nothing, and one wake-up is then all there is for both.
    fn passOn(self: *ThreadPool) void {
        if (self.sleepers.load(.seq_cst) > 0 and self.queue.ready()) self.io.futexWake(u32, &self.epoch.raw, 1);
    }

    /// Sleeps until `epoch` moves past `seen`, or a spurious wake-up.
    fn sleep(self: *ThreadPool, seen: u32) void {
        _ = self.sleepers.fetchAdd(1, .seq_cst);
        defer _ = self.sleepers.fetchSub(1, .seq_cst);
        self.io.futexWaitUncancelable(u32, &self.epoch.raw, seen);
    }
};

/// Spawning fails only when the system is out of threads or memory.
fn spawn(config: std.Thread.SpawnConfig, pool: *ThreadPool) std.Thread.SpawnError!std.Thread {
    return std.Thread.spawn(config, ThreadPool.work, .{pool});
}

/// A task that tells `run` when the task it wraps finished.
const Waiter = struct {
    task: Task = .{ .run = finish },
    inner: *Task,
    io: std.Io,
    done: std.atomic.Value(u32) = .init(0),

    fn finish(task: *Task) void {
        const self: *Waiter = @fieldParentPtr("task", task);
        self.inner.run(self.inner);
        const io = self.io;
        // `self` lives on the stack of `wait`, which may return as soon as this store is seen.
        self.done.store(1, .release);
        io.futexWake(u32, &self.done.raw, 1);
    }

    fn wait(self: *Waiter) void {
        while (self.done.load(.acquire) == 0) self.io.futexWaitUncancelable(u32, &self.done.raw, 0);
    }
};
