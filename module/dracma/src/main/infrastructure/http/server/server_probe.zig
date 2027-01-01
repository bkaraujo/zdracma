//! The health of the server, for the screen Administração: the process, the pool of connections, PostgreSQL measured on
//! a connection of the pool that is free now (none free, it is not measured: the screen never waits for the pool it
//! watches), the threads and the connections of HTTP, the requests of the last minutes (`Meter` of `commons/protocol/http.zig`)
//! and the sessions.
//!
//! The interface of `server/server_probe/`, for the rest of `server/`.
const server_probe = @import("infrastructure/http/server/server_probe/server_probe.zig");
pub const httpOf = server_probe.httpOf;
pub const poolOf = server_probe.poolOf;
pub const threadsOf = server_probe.threadsOf;
const types = @import("infrastructure/http/server/server_probe/types.zig");
pub const ServerProbe = types.ServerProbe;
