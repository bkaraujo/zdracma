//! The client's side of a connection of HTTP/2.
//!
//! This file is its public interface, which `protocol/http2.zig` gives again with the server's; the files of `client/` are
//! private.
const types = @import("protocol/http2/client/types.zig");
pub const ClientError = types.ClientError;
pub const Connection = types.Connection;
