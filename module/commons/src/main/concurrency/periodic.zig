//! `Periodic`: runs a job every few milliseconds on the `ThreadPool`, timed by the `Reactor`, with no thread of its own.
//! The upkeep of an `ObjectPool` (`maintain` and `checkLeases`) is one.
//!
//! Between runs the job is a timer parked in the reactor. `stop` cancels the timer, or lets the run in progress finish,
//! and returns once no run is left; the job is never run again after it. A reactor with no room for the timer is asked
//! again until it has (warned once): the job must not die quietly. Must not move once started.
const std = @import("std");

const reactor_module = @import("concurrency/reactor.zig");
const Reactor = reactor_module.Reactor;
const Task = @import("concurrency/thread_pool.zig").Task;
const logger = @import("logger.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.concurrency";

/// The longest pause before asking a full reactor again.
const retry_ms = 100;

/// What runs at each interval, on a thread of the pool; `context` must live until `stop` returns.
pub const Job = struct {
    context: *anyopaque,
    run: *const fn (context: *anyopaque) void,
};

/// A job and its timer. The interval counts from the end of a run, so two runs never overlap.
pub const Periodic = struct {
    reactor: *Reactor,
    io: std.Io,
    interval_ms: u32,
    job: Job,
    wait: reactor_module.Wait = .{ .task = .{ .run = tick } },
    stopping: std.atomic.Value(bool) = .init(false),
    /// The parked timer and each thread parking it again; `stop` waits for 0, after which nothing touches `self`.
    holds: std.atomic.Value(u32) = .init(0),

    pub fn init(reactor: *Reactor, io: std.Io, interval_ms: u32, job: Job) Periodic {
        return .{ .reactor = reactor, .io = io, .interval_ms = @max(interval_ms, 1), .job = job };
    }

    /// The first run comes after one interval.
    pub fn start(self: *Periodic) reactor_module.ParkError!void {
        logger.trace(module_name, "periodic job starting every {d} ms", .{self.interval_ms});
        self.stopping.store(false, .seq_cst);
        self.holds.store(1, .seq_cst);
        errdefer self.holds.store(0, .seq_cst);
        try self.reactor.park(&self.wait, null, self.interval_ms);
        logger.debug(module_name, "periodic job started (every {d} ms)", .{self.interval_ms});
    }

    pub fn stop(self: *Periodic) void {
        logger.trace(module_name, "periodic job stopping", .{});
        self.stopping.store(true, .seq_cst);
        _ = self.reactor.cancel(&self.wait);
        while (true) {
            const left = self.holds.load(.acquire);
            if (left == 0) return logger.debug(module_name, "periodic job stopped", .{});
            self.io.futexWaitUncancelable(u32, &self.holds.raw, left);
        }
    }

    fn tick(task: *Task) void {
        const wait: *reactor_module.Wait = @fieldParentPtr("task", task);
        const self: *Periodic = @fieldParentPtr("wait", wait);
        if (wait.outcome == .canceled or self.stopping.load(.seq_cst)) return self.leave();
        self.job.run(self.job.context);
        // The timer may fire, and its run end everything, before this thread is done with `self`.
        _ = self.holds.fetchAdd(1, .acq_rel);
        defer self.leave();
        self.again() catch return self.leave();
        // `stop` may have tried to cancel before the timer was parked again.
        if (self.stopping.load(.seq_cst)) _ = self.reactor.cancel(&self.wait);
    }

    /// Parks the timer again. While the reactor is full it holds the thread, a pause at a time.
    fn again(self: *Periodic) reactor_module.ParkError!void {
        var warned = false;
        while (true) {
            return self.reactor.park(&self.wait, null, self.interval_ms) catch |err| {
                if (err != error.Full or self.stopping.load(.seq_cst)) return err;
                if (!warned) logger.warn(module_name, "no room in the reactor for a periodic job: trying again", .{});
                warned = true;

                const atomics = @import("concurrency/atomics.zig");
                atomics.nap(self.io, @min(self.interval_ms, retry_ms));
                continue;
            };
        }
    }

    fn leave(self: *Periodic) void {
        const io = self.io;
        const holds = &self.holds;
        if (holds.fetchSub(1, .acq_rel) == 1) io.futexWake(u32, &holds.raw, 1);
    }
};
