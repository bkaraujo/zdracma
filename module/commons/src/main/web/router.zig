//! The routes of the API, matched in registration order: the first that fits wins, so a literal goes before `{id}`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const logger = @import("logger.zig");
const message = @import("protocol/http/message.zig");
const method_mod = @import("protocol/http/method.zig");
const Method = method_mod.Method;
const route_mod = @import("web/route.zig");
const Route = route_mod.Route;

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.web";
/// Why a route is not registered. `OptionsReserved`: the dispatcher answers `OPTIONS` itself.
pub const RegisterError = route_mod.TemplateError || error{ OptionsReserved, OutOfMemory };

/// The route that fits, owned by the router, and what the path gave to its parameters, in the arena of the request.
pub const Found = struct { route: *const Route, params: []const message.Param };

/// What the router says of a method and a path.
pub const Match = union(enum) {
    found: Found,
    /// The path exists under other methods: the `Allow` value.
    not_allowed: []const u8,
    not_found,
};

/// Owns the list of routes, not their templates. Only read once the server runs.
pub const Router = struct {
    gpa: Allocator,
    routes: std.ArrayList(Route) = .empty,

    pub fn init(gpa: Allocator) Router {
        logger.trace(module_name, "router initializing", .{});
        return .{ .gpa = gpa };
    }

    pub fn deinit(self: *Router) void {
        logger.trace(module_name, "router closing", .{});
        self.routes.deinit(self.gpa);
    }

    /// Register everything before the server starts: the router is not locked.
    /// `OPTIONS` is answered by the dispatcher (from `allow`), so it cannot be registered.
    pub fn register(self: *Router, route: Route) RegisterError!void {
        try route_mod.validate(route.template);
        if (route.method == .options) return error.OptionsReserved;
        try self.routes.append(self.gpa, route);
    }

    pub fn match(self: *const Router, arena: Allocator, method: Method, path: []const u8) Allocator.Error!Match {
        for (self.routes.items) |*route| {
            if (route.method != method) continue;
            if (try route_mod.capture(arena, route.template, path)) |params| return .{ .found = .{ .route = route, .params = params } };
        }
        const methods = try self.allow(arena, path);
        return if (methods.len == 0) .not_found else .{ .not_allowed = methods };
    }

    /// The `Allow` value for `path`: the methods of every route that fits, then `OPTIONS`; empty when none fits.
    pub fn allow(self: *const Router, arena: Allocator, path: []const u8) Allocator.Error![]const u8 {
        var seen = std.EnumSet(Method).empty;
        var out: std.ArrayList(u8) = .empty;
        for (self.routes.items) |route| {
            if (seen.contains(route.method)) continue;
            if ((try route_mod.capture(arena, route.template, path)) == null) continue;
            seen.insert(route.method);
            if (out.items.len > 0) try out.appendSlice(arena, ", ");
            try out.appendSlice(arena, try std.ascii.allocUpperString(arena, @tagName(route.method)));
        }
        if (out.items.len > 0) try out.appendSlice(arena, ", OPTIONS");
        return out.items;
    }
};
