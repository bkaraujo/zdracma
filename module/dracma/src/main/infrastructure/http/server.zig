//! The server mode: `run` serves the API in Protocol Buffers and the web client until the process is told to stop.
//!
//! The public API of `http/server`: the files of `infrastructure/http/server/` are private, and the build refuses them
//! to the rest of the code (`layer`).
const run_of = @import("infrastructure/http/server/run.zig");
pub const run = run_of.run;
