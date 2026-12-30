//! The functions of `Lock`, over the futex of the system.
const std = @import("std");

const types = @import("concurrency/lock/types.zig");

// coverage: off
pub fn acquire(self: *types.Lock) void {
    const atomics = @import("concurrency/atomics.zig");
    for (0..64) |_| {
        if (atomics.swapStrong(u32, &self.state, 0, 1, .acquire) == null) return;
        std.atomic.spinLoopHint();
    }
    while (self.state.swap(2, .acquire) != 0) system().futexWaitUncancelable(u32, &self.state.raw, 2);
}

// coverage: off
pub fn release(self: *types.Lock) void {
    if (self.state.swap(0, .release) == 2) system().futexWake(u32, &self.state.raw, 1);
}

/// The futex of the system, which needs nothing set up.
fn system() std.Io {
    return std.Io.Threaded.global_single_threaded.io();
}
