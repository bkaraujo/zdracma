//! The types of `web/routing`. The functions are in the other files of the directory; a type names the ones that are its
//! methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const http = @import("protocol/http.zig");
const dispatchers = @import("web/routing/dispatcher.zig");
const requests = @import("web/routing/request.zig");
const routers = @import("web/routing/router.zig");

/// One request on its way to its handler; valid only during the call.
pub const WebRequest = struct {
    http: *http.Request,
    /// Dies when the response is written.
    arena: Allocator,
    params: []const http.Param = &.{},

    pub const pathParam = requests.pathParam;
    pub const body = requests.body;
};

/// The function that answers a route; `context` is handed back to it as it was given.
pub const Handler = struct {
    context: ?*anyopaque = null,
    /// An error is logged and answered with a 500 `Problem`; answer expected failures yourself.
    call: *const fn (context: ?*anyopaque, request: *WebRequest) anyerror!http.Response,
};

/// What the router matches and what runs then: method + path template (`/orders/{id}`) + handler.
pub const Route = struct {
    method: http.Method,
    /// Borrowed: it must outlive the router (a literal does).
    template: []const u8,
    /// A 2xx answer with a body is sent with this `Content-Type`.
    produces: http.MediaType = .application_json,
    handler: Handler,
};

/// Why a template is refused: badly written, or the same `{name}` twice.
pub const TemplateError = error{ InvalidTemplate, DuplicateParameter };

/// Why a route is not registered. `OptionsReserved`: the dispatcher answers `OPTIONS` itself.
pub const RegisterError = TemplateError || error{ OptionsReserved, OutOfMemory };

/// The route that fits, owned by the router, and what the path gave to its parameters, in the arena of the request.
pub const Found = struct { route: *const Route, params: []const http.Param };

/// What the router says of a method and a path.
pub const Match = union(enum) {
    found: Found,
    /// The path exists under other methods: the `Allow` value.
    not_allowed: []const u8,
    not_found,
};

/// The routes of the API, matched in registration order: the first that fits wins, so a literal goes before `{id}`.
/// Owns the list of routes, not their templates. Only read once the server runs.
pub const Router = struct {
    gpa: Allocator,
    routes: std.ArrayList(Route) = .empty,

    pub const init = routers.init;
    pub const deinit = routers.deinit;
    pub const register = routers.register;
    pub const match = routers.match;
    pub const allow = routers.allow;
};

/// Joins the router to the HTTP server; the router must outlive it.
pub const Dispatcher = struct {
    router: *const Router,

    pub const handler = dispatchers.handler;
};
