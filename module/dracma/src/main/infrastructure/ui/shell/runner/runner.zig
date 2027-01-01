//! The methods of `Runner`.
const concurrency = @import("commons/concurrency.zig");
const types = @import("infrastructure/ui/shell/runner/types.zig");
const Job = types.Job;
const Runner = types.Runner;

/// Hands `value` to the runner. `T` has `work(*T) void`, `land(*T) void` and `deinit(*T) void`.
pub fn submit(self: *Runner, comptime T: type, value: T) !void {
    // The job with its value, in one allocation, freed by `end`.
    const Held = struct {
        job: Job,
        value: T,

        fn work(job: *Job) void {
            const held: *@This() = @fieldParentPtr("job", job);
            held.value.work();
        }

        fn end(job: *Job, land_it: bool) void {
            const held: *@This() = @fieldParentPtr("job", job);
            if (land_it) held.value.land();
            held.value.deinit();
            job.runner.gpa.destroy(held);
        }
    };
    const held = try self.gpa.create(Held);
    errdefer self.gpa.destroy(held);
    held.* = .{ .value = value, .job = .{ .task = .{ .run = run }, .runner = self, .work_fn = Held.work, .end_fn = Held.end } };
    const pool = self.pool orelse return self.queued.add(&held.job);
    try pool.submitWait(&held.job.task);
}

fn run(task: *concurrency.Task) void {
    const job: *Job = @fieldParentPtr("task", task);
    job.runner.finish(job);
}

pub fn finish(self: *Runner, job: *Job) void {
    job.work_fn(job);
    self.mutex.lockUncancelable(self.io);
    self.done.add(job);
    self.mutex.unlock(self.io);
    if (self.wake) |wake| wake.wake_fn(wake.context);
}

/// Works the next job here, without a pool; false when none waits.
pub fn step(self: *Runner) bool {
    const job = self.queued.take() orelse return false;
    finish(self, job);
    return true;
}

/// Hands the answers of the jobs that ended to the app, on its thread; true when there was one.
pub fn drain(self: *Runner) bool {
    var landed = false;
    while (next(self)) |job| : (landed = true) job.end_fn(job, true);
    return landed;
}

fn next(self: *Runner) ?*Job {
    self.mutex.lockUncancelable(self.io);
    defer self.mutex.unlock(self.io);
    return self.done.take();
}

/// Lets the jobs already asked for be done (a change on its way is not cut), then drops their answers: the app is
/// closing. The pool, where there is one, is closed by its owner before this.
pub fn deinit(self: *Runner) void {
    while (self.step()) {}
    while (next(self)) |job| job.end_fn(job, false);
}
