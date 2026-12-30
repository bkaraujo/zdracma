//! The type of `time/clock`, with its constant. The functions are in the other files of the directory; the type names the
//! ones that are its methods.
const builtin = @import("builtin");

const stopwatches = @import("time/clock/stopwatch.zig");

/// Whether the stopwatches measure: only when compiled in debug mode.
pub const enabled = builtin.mode == .debug;

/// A mark in time, in microseconds of `micros`; a type of no size when `enabled` is false.
pub const Stopwatch = struct {
    at: if (enabled) i64 else void,

    pub const start = stopwatches.start;
    pub const elapsed = stopwatches.elapsed;
    pub const lap = stopwatches.lap;
    pub const trace = stopwatches.trace;
    pub const verbose = stopwatches.verbose;
    pub const debug = stopwatches.debug;
};
