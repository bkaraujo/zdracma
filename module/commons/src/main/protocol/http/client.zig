//! The client of HTTP: one server, HTTP/2 by prior knowledge with fallback to HTTP/1.1, one connection kept between calls.
//!
//! This file is its public interface, which `protocol/http.zig` gives again with the messages; the files of `client/` are
//! private.
const types = @import("protocol/http/client/types.zig");
pub const Call = types.Call;
pub const Client = types.Client;
pub const ClientConfig = types.ClientConfig;
pub const ClientError = types.ClientError;
pub const Protocol = types.Protocol;
pub const Reply = types.Reply;
pub const Spoken = types.Spoken;
