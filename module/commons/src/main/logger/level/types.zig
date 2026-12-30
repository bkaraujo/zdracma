//! The type of `logger/level`. The functions are in `level.zig`; the type names the ones that are its methods.
const levels = @import("logger/level/level.zig");

/// From the least to the most serious: `reaches` compares by this order. `off` is a threshold that lets nothing pass.
pub const LogLevel = enum {
    off,
    verbose,
    trace,
    debug,
    info,
    warn,
    @"error",
    fatal,

    pub const label = levels.label;
    pub const color = levels.color;
    pub const reaches = levels.reaches;
};
