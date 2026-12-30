//! The server's side of a connection of HTTP/2.
//!
//! This file is its public interface, which `protocol/http2.zig` gives again with the client's; the files of `server/` are
//! private.
const types = @import("protocol/http2/server/types.zig");
pub const Respond = types.Respond;
pub const Session = types.Session;
pub const SessionConfig = types.SessionConfig;
