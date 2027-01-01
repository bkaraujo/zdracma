//! The health of this process: `process`, its version, its memory, how long it has been up and the recent warnings of the
//! log.
//!
//! The public API of `health`: the files of `infrastructure/health/` are private, and the build refuses them to the
//! rest of the code (`layer`).
pub const process = @import("infrastructure/health/process.zig");
