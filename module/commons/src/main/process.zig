//! The process itself: `signals`, SIGINT and SIGTERM read as data.
//!
//! The public API of `process`: the files of `process/` are private.
pub const signals = @import("process/signals/signals.zig");
