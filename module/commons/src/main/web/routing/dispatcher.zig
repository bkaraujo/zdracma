//! The functions of `Dispatcher`, the end of the HTTP chain for a REST/JSON API: routes the request, answers `OPTIONS`, 404
//! and 405 as `Problem`s, and turns a handler's error into a 500 `Problem` (logged, never leaked).
const std = @import("std");
const Allocator = std.mem.Allocator;

const http = @import("protocol/http.zig");
const replies = @import("web/reply/types.zig");
const types = @import("web/routing/types.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.web.routing";

/// The `ServerConfig.handler` of the HTTP server; `self` must outlive it.
pub fn handler(self: *types.Dispatcher) http.Handler {
    return .{ .context = self, .call = dispatch };
}

fn dispatch(context: ?*anyopaque, arena: Allocator, request: *http.Request) anyerror!http.Response {
    const self: *types.Dispatcher = @ptrCast(@alignCast(context));
    if (request.method == .options) return preflight(self.router, arena, request.path);
    return switch (try self.router.match(arena, request.method, request.path)) {
        .found => |found| run(arena, request, found),
        .not_allowed => |methods| withAllow(arena, .method_not_allowed, methods),
        .not_found => replies.Problem.of(.not_found).response(arena),
    };
}

fn preflight(router: *const types.Router, arena: Allocator, path: []const u8) anyerror!http.Response {
    const methods = try router.allow(arena, path);
    if (methods.len == 0) return replies.Problem.of(.not_found).response(arena);
    var out = http.Response.noContent();
    try out.header(arena, "allow", methods);
    return out;
}

fn withAllow(arena: Allocator, status: http.Status, methods: []const u8) anyerror!http.Response {
    var out = try replies.Problem.of(status).response(arena);
    try out.header(arena, "allow", methods);
    return out;
}

fn run(arena: Allocator, request: *http.Request, found: types.Found) anyerror!http.Response {
    var asked: types.WebRequest = .{ .http = request, .arena = arena, .params = found.params };
    const route = found.route;

    const logger = @import("logger.zig");
    var out = route.handler.call(route.handler.context, &asked) catch |err| {
        // The template, not the path: that one comes from outside, may break the line and has the ids of someone.
        logger.@"error"(module_name, "{t} {s}: {t}", .{ request.method, route.template, err });
        return replies.Problem.of(.internal_server_error).response(arena);
    };
    if (out.status.hasBody() and out.status.code() < 300) try out.mediaType(arena, route.produces);
    return out;
}
