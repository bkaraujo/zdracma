//! What the adapters of the client mode share: the server, reached through a `Transport` (the HTTP client of
//! `commons`, or the routes themselves in the tests), the token of the session in `Authorization: Bearer`, and the
//! bodies in Protocol Buffers both ways. A reply the server sent is an `Outcome`; a server that cannot be reached is
//! `error.Unreachable`, anything else that fails on the way is `error.Failed`.
//!
//! The interface of `client/remote/`, read as `client.remote`.
const remote = @import("infrastructure/http/client/remote/remote.zig");
pub const denied = remote.denied;
pub const expired = remote.expired;
pub const failed_refusal = remote.failed_refusal;
pub const gone = remote.gone;
const routes = @import("infrastructure/http/client/remote/routes.zig");
pub const Outcome = routes.Outcome;
pub const route = routes.route;
pub const route2 = routes.route2;
pub const transportOf = routes.transportOf;
pub const unreachable_refusal = routes.unreachable_refusal;
const types = @import("infrastructure/http/client/remote/types.zig");
pub const Error = types.Error;
pub const Remote = types.Remote;
pub const Transport = types.Transport;
