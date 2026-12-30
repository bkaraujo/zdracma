//! The end of the HTTP chain for a REST/JSON API: routes the request, answers `OPTIONS`, 404 and 405 as `Problem`s, and
//! turns a handler's error into a 500 `Problem` (logged, never leaked).
const std = @import("std");
const Allocator = std.mem.Allocator;

const message = @import("protocol/http/message.zig");
const server = @import("protocol/http/server.zig");
const status_mod = @import("protocol/http/status.zig");
const problem_mod = @import("web/problem.zig");
const Problem = problem_mod.Problem;
const router_mod = @import("web/router.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.web";

/// Joins the router to the HTTP server; the router must outlive it.
pub const Dispatcher = struct {
    router: *const router_mod.Router,

    /// The `Config.handler` of the HTTP server; `self` must outlive it.
    pub fn handler(self: *Dispatcher) server.Handler {
        return .{ .context = self, .call = dispatch };
    }
};

fn dispatch(context: ?*anyopaque, arena: Allocator, request: *message.Request) anyerror!message.Response {
    const self: *Dispatcher = @ptrCast(@alignCast(context));
    if (request.method == .options) return preflight(self.router, arena, request.path);
    return switch (try self.router.match(arena, request.method, request.path)) {
        .found => |found| run(arena, request, found),
        .not_allowed => |methods| withAllow(arena, .method_not_allowed, methods),
        .not_found => Problem.of(.not_found).response(arena),
    };
}

fn preflight(router: *const router_mod.Router, arena: Allocator, path: []const u8) anyerror!message.Response {
    const methods = try router.allow(arena, path);
    if (methods.len == 0) return Problem.of(.not_found).response(arena);
    var out = message.Response.noContent();
    try out.header(arena, "allow", methods);
    return out;
}

fn withAllow(arena: Allocator, status: status_mod.Status, methods: []const u8) anyerror!message.Response {
    var out = try Problem.of(status).response(arena);
    try out.header(arena, "allow", methods);
    return out;
}

fn run(arena: Allocator, request: *message.Request, found: router_mod.Found) anyerror!message.Response {
    const request_mod = @import("web/request.zig");
    var web: request_mod.WebRequest = .{ .http = request, .arena = arena, .params = found.params };
    const route = found.route;

    const logger = @import("logger.zig");
    var out = route.handler.call(route.handler.context, &web) catch |err| {
        // The template, not the path: that one comes from outside, may break the line and has the ids of someone.
        logger.@"error"(module_name, "{t} {s}: {t}", .{ request.method, route.template, err });
        return Problem.of(.internal_server_error).response(arena);
    };
    if (out.status.hasBody() and out.status.code() < 300) try out.mediaType(arena, route.produces);
    return out;
}
