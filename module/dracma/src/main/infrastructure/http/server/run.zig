//! The server mode of `dracma`. Everything runs on one shared pool of threads, timed by one reactor: the HTTP server,
//! the upkeep of the database pool and whatever else turns asynchronous. SIGINT and SIGTERM end it in order: the
//! server, the upkeep, the database pool, the reactor, then the threads, each logging its closing. The screen
//! Administração watches it all: the requests are measured by the first filter (`meter`), the warnings and errors of
//! the log are kept in a ring (`recent`), and the probe reads the rest when asked.
//!
//! The interface of `server/run/`, for the rest of `server/` and for `server.zig`, which gives it out.
const run_of = @import("infrastructure/http/server/run/run.zig");
pub const run = run_of.run;
