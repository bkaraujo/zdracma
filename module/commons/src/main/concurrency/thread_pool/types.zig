//! The types of `concurrency/thread_pool`. The functions are in `thread_pool.zig`; a type names the ones that are its
//! methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Ring = @import("concurrency/ring/types.zig").Ring;
const thread_pools = @import("concurrency/thread_pool/thread_pool.zig");

/// The smallest stack of a thread here: safe builds keep a 256 KiB signal stack in each thread's TLS, and glibc refuses
/// a thread whose stack does not hold its TLS.
pub const min_stack_kb = 1024;

/// The work: embed it in your own struct and get back to it with `@fieldParentPtr`.
pub const Task = struct {
    run: *const fn (task: *Task) void,
};

/// The size of a pool of threads; `normalized` raises the values too low to work.
pub const ThreadPoolOptions = struct {
    /// Threads; at least one.
    size: u16 = 10,
    /// Tasks waiting for a thread; rounded up to a power of two.
    queue: u32 = 256,
    /// Stack of each thread, in KiB; at least `min_stack_kb`.
    stack_kb: u32 = 1024,
    /// How often `deinit` reports the tasks it is still waiting for.
    report_ms: u32 = 5000,

    pub const normalized = thread_pools.normalized;
};

/// Why a task was not queued, and so will not run: the pool closed, or its queue has no room now.
pub const SubmitError = error{ Closed, Full };

/// The threads and the queue they take tasks from; no task runs on them before `start`. It must not move after that.
pub const ThreadPool = struct {
    gpa: Allocator,
    io: std.Io,
    options: ThreadPoolOptions,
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

    /// How the pool is now, for a screen that watches it; a snapshot, not exact while tasks come and go.
    pub const Stats = struct {
        threads: u32,
        /// Threads running a task (those not asleep waiting for one).
        busy: u32,
        /// Tasks waiting for a thread.
        queued: u32,
        queue_capacity: u32,
    };

    pub const init = thread_pools.init;
    pub const start = thread_pools.start;
    pub const deinit = thread_pools.deinit;
    pub const close = thread_pools.close;
    pub const submit = thread_pools.submit;
    pub const submitWait = thread_pools.submitWait;
    pub const run = thread_pools.run;
    pub const owns = thread_pools.owns;
    pub const stats = thread_pools.stats;
    pub const pendingCount = thread_pools.pendingCount;
};

/// A task that tells `ThreadPool.run` when the task it wraps finished.
pub const Waiter = struct {
    task: Task = .{ .run = thread_pools.finish },
    inner: *Task,
    io: std.Io,
    done: std.atomic.Value(u32) = .init(0),
};
