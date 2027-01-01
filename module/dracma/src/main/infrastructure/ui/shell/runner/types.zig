//! The types of `shell/runner`. The functions are in the other files of the directory; a type names the ones that are
//! its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const concurrency = @import("commons/concurrency.zig");
const line = @import("infrastructure/ui/shell/runner/line.zig");
const runners = @import("infrastructure/ui/shell/runner/runner.zig");

/// What wakes the loop of the window when a job ended.
pub const Wake = struct {
    context: *anyopaque,
    wake_fn: *const fn (context: *anyopaque) void,
};

/// What the runner knows of a job of any type: it is a field of the `Held` that `submit` makes, and is found by it.
pub const Job = struct {
    task: concurrency.Task,
    runner: *Runner,
    next: ?*Job = null,
    work_fn: *const fn (job: *Job) void,
    /// Frees the job; with `land`, hands the answer to the app first.
    end_fn: *const fn (job: *Job, land: bool) void,
};

/// The queues of the app, each with a thread of its own, so that what waits in one never holds another: the changes, in
/// the order asked; the reads, on connections of their own; and the work of this device (a file being read). One that is
/// missing has its calls made as a change is.
pub const Queues = struct { write: ?*Runner = null, read: ?*Runner = null, local: ?*Runner = null };

/// Jobs in order, linked through themselves.
pub const Line = struct {
    first: ?*Job = null,
    last: ?*Job = null,

    pub const add = line.add;
    pub const take = line.take;
};

/// One queue of jobs and their answers. The jobs point to it, so it stays where it is while there is one.
pub const Runner = struct {
    gpa: Allocator,
    io: Io,
    /// One thread; null when the jobs are stepped by hand.
    pool: ?*concurrency.ThreadPool = null,
    wake: ?Wake = null,
    mutex: Io.Mutex = .init,
    /// Waiting to be stepped, without a pool.
    queued: Line = .{},
    /// Worked, waiting to land.
    done: Line = .{},

    pub const submit = runners.submit;
    pub const finish = runners.finish;
    pub const step = runners.step;
    pub const drain = runners.drain;
    pub const deinit = runners.deinit;
};
