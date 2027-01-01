//! The types of `client/remote`. The functions are in the other files of the directory; a type names the ones that are
//! its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const http = @import("commons/protocol/http.zig");
const remote = @import("infrastructure/http/client/remote/remote.zig");
const routes = @import("infrastructure/http/client/remote/routes.zig");

/// Why a call has no answer to give: a refusal of the server is none of these, but an `Outcome`.
pub const Error = error{
    /// The server could not be reached, or stopped answering.
    Unreachable,
    /// The server answered something this client cannot read, or the call could not be made.
    Failed,
    OutOfMemory,
};

/// How a call reaches the server.
pub const Transport = struct {
    context: *anyopaque,
    send_fn: *const fn (*anyopaque, Allocator, http.Call) Error!http.Reply,

    pub const send = routes.send;
};

/// The server as the adapters call it, and the session open there. Owns the token and the texts of `said`.
pub const Remote = struct {
    gpa: Allocator,
    transport: Transport,
    /// The token of the open session; empty while none is.
    token: std.ArrayList(u8) = .empty,
    /// The texts of the last refusal of the server (its key and parameters), which outlive the arena of its call until
    /// the next one.
    said: std.ArrayList(u8) = .empty,
    /// The session of another `Remote`, over another connection, which this one calls with; none, its own.
    of: ?*Remote = null,
    /// What the next calls name to the server of what the screens show (`screen_views.zig`); empty, nothing.
    views: []const u8 = "",
    /// Held while the token is written or copied: the two connections are on different threads.
    guard: std.atomic.Mutex = .unlocked,

    pub const deinit = remote.deinit;
    pub const keep = remote.keep;
    pub const forget = remote.forget;
    pub const hold = remote.hold;
    pub const call = remote.call;
};
