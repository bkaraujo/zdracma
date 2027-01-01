//! The types of `shell/background`. The functions are in the other files of the directory; a type names the ones that
//! are its methods.
const concurrency = @import("commons/concurrency.zig");
const background = @import("infrastructure/ui/shell/background/background.zig");
const lanes = @import("infrastructure/ui/shell/background/lane.zig");
const runners = @import("infrastructure/ui/shell/runner.zig");

/// The thread of one queue.
pub const Lane = struct {
    pool: ?concurrency.ThreadPool = null,
    runner: ?runners.Runner = null,

    pub const stop = lanes.stop;
};

/// The threads of the calls that wait, and the event that wakes the loop of the window when one ends. Where one cannot
/// be had, its calls are made as those of the changes, or on the thread of the window.
pub const Background = struct {
    write: Lane = .{},
    read: Lane = .{},
    local: Lane = .{},
    event: i32 = -1,

    pub const start = background.start;
    pub const stop = background.stop;
};
