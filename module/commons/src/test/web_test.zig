const std = @import("std");

const message = @import("protocol/http/message.zig");
const problem_mod = @import("web/problem.zig");
const Problem = problem_mod.Problem;
const reply = @import("web/reply.zig");
const request_mod = @import("web/request.zig");
const WebRequest = request_mod.WebRequest;
const route_mod = @import("web/route.zig");
const router_mod = @import("web/router.zig");
const Router = router_mod.Router;

const NewOrder = struct { name: []const u8, quantity: u32 = 1 };

fn find(_: ?*anyopaque, req: *WebRequest) anyerror!message.Response {
    const id = req.pathParam("id") orelse return error.NoId;
    return reply.ok(req.arena, .{ .id = id });
}

fn create(_: ?*anyopaque, req: *WebRequest) anyerror!message.Response {
    const order = req.body(NewOrder) catch return Problem.of(.bad_request).response(req.arena);
    return reply.created(req.arena, order);
}

fn remove(_: ?*anyopaque, _: *WebRequest) anyerror!message.Response {
    return message.Response.noContent();
}

fn broken(_: ?*anyopaque, _: *WebRequest) anyerror!message.Response {
    return error.Boom;
}

fn conflict(_: ?*anyopaque, req: *WebRequest) anyerror!message.Response {
    return (Problem{ .status = .conflict, .detail = "taken", .code = "order.conflict" }).response(req.arena);
}

fn newRouter() !Router {
    var router = Router.init(std.testing.allocator);
    errdefer router.deinit();
    try router.register(.{ .method = .get, .template = "/orders/new", .handler = .{ .call = conflict } });
    try router.register(.{ .method = .get, .template = "/orders/{id}", .handler = .{ .call = find } });
    try router.register(.{ .method = .delete, .template = "/orders/{id}", .handler = .{ .call = remove } });
    try router.register(.{ .method = .post, .template = "/orders", .handler = .{ .call = create } });
    try router.register(.{ .method = .get, .template = "/boom", .handler = .{ .call = broken } });
    try router.register(.{ .method = .get, .template = "/orders/{id}/dup", .handler = .{ .call = find } });
    return router;
}

/// The whole answer (head and body) to a raw request, through the HTTP exchange and the dispatcher.
fn answer(router: *const Router, text: []const u8, out: *std.Io.Writer.Allocating) !void {
    const dispatcher_mod = @import("web/dispatcher.zig");
    var dispatcher: dispatcher_mod.Dispatcher = .{ .router = router };

    const server_mod = @import("protocol/http/server.zig");
    var server = server_mod.Server.init(std.testing.allocator, std.testing.io, .{ .handler = dispatcher.handler() });
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var reader = std.Io.Reader.fixed(text);
    _ = try server.exchange(arena.allocator(), &reader, &out.writer);
}

fn expectAnswer(router: *const Router, text: []const u8, needles: []const []const u8) !void {
    var out = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer out.deinit();
    try answer(router, text, &out);
    for (needles) |needle| {
        if (std.mem.find(u8, out.written(), needle) == null) {
            std.debug.print("missing \"{s}\" in:\n{s}\n", .{ needle, out.written() });
            return error.TestExpectedEqual;
        }
    }
}

test "a path parameter reaches the handler and the answer is JSON" {
    var router = try newRouter();
    defer router.deinit();
    try expectAnswer(&router, "GET /orders/42 HTTP/1.1\r\n\r\n", &.{
        "HTTP/1.1 200 OK\r\n", "content-type: application/json; charset=UTF-8\r\n", "{\"id\":\"42\"}",
    });
}

test "the first route that fits wins: a literal before a parameter" {
    var router = try newRouter();
    defer router.deinit();
    try expectAnswer(&router, "GET /orders/new HTTP/1.1\r\n\r\n", &.{
        "HTTP/1.1 409 Conflict\r\n",
        "{\"type\":\"about:blank\",\"title\":\"Conflict\",\"status\":409,\"detail\":\"taken\",\"code\":\"order.conflict\"}",
    });
}

test "the JSON body binds to a type, with defaults" {
    var router = try newRouter();
    defer router.deinit();
    try expectAnswer(&router, "POST /orders HTTP/1.1\r\nContent-Length: 15\r\n\r\n{\"name\":\"tea\"}\n", &.{
        "HTTP/1.1 201 Created\r\n", "{\"name\":\"tea\",\"quantity\":1}",
    });
}

test "a body that does not bind is the handler's to answer" {
    var router = try newRouter();
    defer router.deinit();
    try expectAnswer(&router, "POST /orders HTTP/1.1\r\nContent-Length: 1\r\n\r\n{", &.{"HTTP/1.1 400 Bad Request\r\n"});
    try expectAnswer(&router, "POST /orders HTTP/1.1\r\nContent-Length: 2\r\n\r\n{}", &.{"HTTP/1.1 400 Bad Request\r\n"});
    try expectAnswer(&router, "POST /orders HTTP/1.1\r\n\r\n", &.{"HTTP/1.1 400 Bad Request\r\n"});
}

test "a non-2xx answer keeps its type; 204 has no body" {
    var router = try newRouter();
    defer router.deinit();
    try expectAnswer(&router, "DELETE /orders/1 HTTP/1.1\r\n\r\n", &.{"HTTP/1.1 204 No Content\r\n"});
}

test "an unknown path is a 404 problem" {
    var router = try newRouter();
    defer router.deinit();
    try expectAnswer(&router, "GET /nowhere HTTP/1.1\r\n\r\n", &.{ "HTTP/1.1 404 Not Found\r\n", "\"title\":\"Not Found\",\"status\":404" });
}

test "a known path under another method is a 405 with Allow" {
    var router = try newRouter();
    defer router.deinit();
    try expectAnswer(&router, "PUT /orders/7 HTTP/1.1\r\n\r\n", &.{ "HTTP/1.1 405 Method Not Allowed\r\n", "allow: GET, DELETE, OPTIONS\r\n" });
}

test "OPTIONS answers from the routes, without a handler" {
    var router = try newRouter();
    defer router.deinit();
    try expectAnswer(&router, "OPTIONS /orders HTTP/1.1\r\n\r\n", &.{ "HTTP/1.1 204 No Content\r\n", "allow: POST, OPTIONS\r\n" });
    try expectAnswer(&router, "OPTIONS /nowhere HTTP/1.1\r\n\r\n", &.{"HTTP/1.1 404 Not Found\r\n"});
}

test "a handler error is a 500 problem that leaks nothing" {
    var router = try newRouter();
    defer router.deinit();
    var out = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer out.deinit();
    try answer(&router, "GET /boom HTTP/1.1\r\n\r\n", &out);
    try std.testing.expect(std.mem.find(u8, out.written(), "HTTP/1.1 500 Internal Server Error\r\n") != null);
    try std.testing.expect(std.mem.find(u8, out.written(), "Boom") == null);
}

test "a handler error is logged with the template of its route, never the path" {
    var router = Router.init(std.testing.allocator);
    defer router.deinit();
    try router.register(.{ .method = .get, .template = "/people/{id}", .handler = .{ .call = broken } });

    const logger = @import("logger.zig");
    const memory_channel = @import("logger/memory_channel.zig");
    var sink = memory_channel.MemoryChannel.init(std.testing.allocator);
    defer sink.deinit();
    logger.setChannel(sink.channel());
    defer logger.deinit();
    var out = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer out.deinit();
    try answer(&router, "GET /people/52998224725%0Aforged HTTP/1.1\r\n\r\n", &out);
    try std.testing.expectEqual(1, sink.count());
    try std.testing.expect(std.mem.endsWith(u8, sink.line(0), "get /people/{id}: Boom"));
}

test "a handler that misses its parameter fails like any error" {
    var router = try newRouter();
    defer router.deinit();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var http: message.Request = .{ .method = .get, .path = "/x" };
    var web: WebRequest = .{ .http = &http, .arena = arena.allocator() };
    try std.testing.expectEqual(null, web.pathParam("id"));
    try std.testing.expectError(error.NoId, find(null, &web));
}

test "registration refuses bad templates, OPTIONS and repeated parameters" {
    var router = Router.init(std.testing.allocator);
    defer router.deinit();
    const handler: route_mod.Handler = .{ .call = remove };
    try std.testing.expectError(error.InvalidTemplate, router.register(.{ .method = .get, .template = "", .handler = handler }));
    try std.testing.expectError(error.InvalidTemplate, router.register(.{ .method = .get, .template = "orders", .handler = handler }));
    try std.testing.expectError(error.InvalidTemplate, router.register(.{ .method = .get, .template = "/{order-id}", .handler = handler }));
    try std.testing.expectError(error.InvalidTemplate, router.register(.{ .method = .get, .template = "/{}", .handler = handler }));
    try std.testing.expectError(error.InvalidTemplate, router.register(.{ .method = .get, .template = "/{1a}", .handler = handler }));
    try std.testing.expectError(error.InvalidTemplate, router.register(.{ .method = .get, .template = "/a{id}", .handler = handler }));
    try std.testing.expectError(error.InvalidTemplate, router.register(.{ .method = .get, .template = "/{id", .handler = handler }));
    try std.testing.expectError(error.DuplicateParameter, router.register(.{ .method = .get, .template = "/{id}/{id}", .handler = handler }));
    try std.testing.expectError(error.OptionsReserved, router.register(.{ .method = .options, .template = "/x", .handler = handler }));
    try router.register(.{ .method = .get, .template = "//a//{b}/{c}/", .handler = handler });
    try std.testing.expectEqual(1, router.routes.items.len);
}

test "matching refuses repeated slashes and compares whole segments" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const params = (try route_mod.capture(arena.allocator(), "/a/{x}/b", "/a/1/b/")).?;
    try std.testing.expectEqualStrings("x", params[0].name);
    try std.testing.expectEqualStrings("1", params[0].value);
    for ([_][]const u8{ "/a//1/b", "//a/1/b", "/a/1//b" }) |path| {
        try std.testing.expectEqual(null, try route_mod.capture(arena.allocator(), "/a/{x}/b", path));
    }
    try std.testing.expectEqual(null, try route_mod.capture(arena.allocator(), "/a/{x}", "/a"));
    try std.testing.expectEqual(null, try route_mod.capture(arena.allocator(), "/a", "/a/b"));
    try std.testing.expectEqual(null, try route_mod.capture(arena.allocator(), "/a", "/b"));
}

test "Allow lists each method once, in registration order" {
    var router = try newRouter();
    defer router.deinit();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqualStrings("GET, DELETE, OPTIONS", try router.allow(arena.allocator(), "/orders/new/"));
    try std.testing.expectEqualStrings("", try router.allow(arena.allocator(), "/x"));
}

test "path parameters are found by name among several" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const params = (try route_mod.capture(arena.allocator(), "/a/{x}/{y}", "/a/1/2")).?;
    var http: message.Request = .{ .method = .get, .path = "/a/1/2" };
    const web: WebRequest = .{ .http = &http, .arena = arena.allocator(), .params = params };
    try std.testing.expectEqualStrings("2", web.pathParam("y").?);
}
