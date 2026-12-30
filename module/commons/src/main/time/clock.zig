//! The clock: a time that only goes forward, read with no allocation and no `Io`, in the unit asked: `nanos`, `micros`,
//! `millis` or `seconds`.
//!
//! `Stopwatch` is for marking code: `var watch: time.clock.Stopwatch = .start();` marks, `watch.elapsed()` is the time
//! since the mark, `watch.lap()` is the time since the last mark and marks again, and `watch.trace(...)` logs what was
//! done with its time. Compiled in a release mode (`enabled` is false) it is a no-op: it holds nothing, reads no clock and
//! logs nothing, so the marks may stay in the code.
//!
//! The interface of `time/clock/`, read as `time.clock`.
const clocks = @import("time/clock/clock.zig");
pub const micros = clocks.micros;
pub const millis = clocks.millis;
pub const nanos = clocks.nanos;
pub const seconds = clocks.seconds;
const types = @import("time/clock/types.zig");
pub const Stopwatch = types.Stopwatch;
pub const enabled = types.enabled;
