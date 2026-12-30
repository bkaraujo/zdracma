//! The functions of `Router`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const logger = @import("logger.zig");
const http = @import("protocol/http.zig");
const templates = @import("web/routing/template.zig");
const types = @import("web/routing/types.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.web.routing";

pub fn init(gpa: Allocator) types.Router {
    logger.trace(module_name, "router initializing", .{});
    return .{ .gpa = gpa };
}

pub fn deinit(self: *types.Router) void {
    logger.trace(module_name, "router closing", .{});
    self.routes.deinit(self.gpa);
}

/// Register everything before the server starts: the router is not locked.
/// `OPTIONS` is answered by the dispatcher (from `allow`), so it cannot be registered.
pub fn register(self: *types.Router, route: types.Route) types.RegisterError!void {
    try templates.validate(route.template);
    if (route.method == .options) return error.OptionsReserved;
    try self.routes.append(self.gpa, route);
}

pub fn match(self: *const types.Router, arena: Allocator, method: http.Method, path: []const u8) Allocator.Error!types.Match {
    for (self.routes.items) |*route| {
        if (route.method != method) continue;
        if (try templates.capture(arena, route.template, path)) |params| return .{ .found = .{ .route = route, .params = params } };
    }
    const methods = try self.allow(arena, path);
    return if (methods.len == 0) .not_found else .{ .not_allowed = methods };
}

/// The `Allow` value for `path`: the methods of every route that fits, then `OPTIONS`; empty when none fits.
pub fn allow(self: *const types.Router, arena: Allocator, path: []const u8) Allocator.Error![]const u8 {
    var seen = std.EnumSet(http.Method).empty;
    var out: std.ArrayList(u8) = .empty;
    for (self.routes.items) |route| {
        if (seen.contains(route.method)) continue;
        if ((try templates.capture(arena, route.template, path)) == null) continue;
        seen.insert(route.method);
        if (out.items.len > 0) try out.appendSlice(arena, ", ");
        try out.appendSlice(arena, try std.ascii.allocUpperString(arena, @tagName(route.method)));
    }
    if (out.items.len > 0) try out.appendSlice(arena, ", OPTIONS");
    return out.items;
}
