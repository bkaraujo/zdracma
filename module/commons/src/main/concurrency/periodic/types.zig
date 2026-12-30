//! The types of `concurrency/periodic`. The functions are in `periodic.zig`; a type names the ones that are its methods.
const std = @import("std");

const periodics = @import("concurrency/periodic/periodic.zig");
const reactors = @import("concurrency/reactor/types.zig");

/// What runs at each interval, on a thread of the pool; `context` must live until `stop` returns.
pub const Job = struct {
    context: *anyopaque,
    run: *const fn (context: *anyopaque) void,
};

/// A job and its timer. The interval counts from the end of a run, so two runs never overlap. Must not move once
/// started.
pub const Periodic = struct {
    reactor: *reactors.Reactor,
    io: std.Io,
    interval_ms: u32,
    job: Job,
    wait: reactors.Wait = .{ .task = .{ .run = periodics.tick } },
    stopping: std.atomic.Value(bool) = .init(false),
    /// The parked timer and each thread parking it again; `stop` waits for 0, after which nothing touches `self`.
    holds: std.atomic.Value(u32) = .init(0),

    pub const init = periodics.init;
    pub const start = periodics.start;
    pub const stop = periodics.stop;
};
