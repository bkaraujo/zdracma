//! HTTP/2, one connection at a time: `Session` is the server's side of it (`http2/server.zig`) and `Connection` the
//! client's (`http2/client.zig`). See `protocol/http2/AGENTS.md`.
//!
//! This file is the public API, used by `protocol/http`: who serves or calls uses `protocol/http.zig`, which speaks both
//! versions. The two files above are the interface of each side; the directories of `protocol/http2/` are private, and the
//! build refuses them to `protocol/http` (`layer`).
const client = @import("protocol/http2/client.zig");
pub const ClientError = client.ClientError;
pub const Connection = client.Connection;
const server = @import("protocol/http2/server.zig");
pub const Respond = server.Respond;
pub const Session = server.Session;
pub const SessionConfig = server.SessionConfig;
pub const preface = @import("protocol/http2/wire/types.zig").preface;
