//! The methods of `Line`.
const types = @import("infrastructure/ui/shell/runner/types.zig");
const Job = types.Job;
const Line = types.Line;

pub fn add(self: *Line, job: *Job) void {
    job.next = null;
    if (self.last) |last| last.next = job else self.first = job;
    self.last = job;
}

pub fn take(self: *Line) ?*Job {
    const job = self.first orelse return null;
    self.first = job.next;
    if (self.first == null) self.last = null;
    return job;
}
