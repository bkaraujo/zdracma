const std = @import("std");

const logger = @import("commons/logger.zig");
const message = @import("commons/protocol/http/message.zig");

fn api(_: ?*anyopaque, _: std.mem.Allocator, _: *message.Request) anyerror!message.Response {
    return message.Response.init(.ok, "api");
}

/// Sends a request for `target` through the filter; the answer must be the one of the handler.
fn ask(target: []const u8) !void {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();

    const server_mod = @import("commons/protocol/http/server.zig");

    const request_log = @import("infrastructure/http/server/request_log.zig");
    const filters = [_]server_mod.Filter{request_log.filter};
    var server = server_mod.Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = api }, .filters = &filters });
    var out = std.Io.Writer.Allocating.init(arena.allocator());
    var reader = std.Io.Reader.fixed(try std.fmt.allocPrint(arena.allocator(), "GET {s} HTTP/1.1\r\n\r\n", .{target}));
    _ = try server.exchange(arena.allocator(), &reader, &out.writer);
    try std.testing.expect(std.mem.endsWith(u8, out.written(), "\r\n\r\napi"));
}

test "each URL asked goes to the log at debug, on one line and without what was searched" {
    const memory_channel = @import("commons/logger/memory_channel.zig");
    var sink = memory_channel.MemoryChannel.init(std.testing.allocator);
    defer sink.deinit();
    logger.setChannel(sink.channel());
    defer logger.deinit();
    logger.setLevel(.debug);

    const cases = [_]struct { []const u8, []const u8 }{
        .{ "/", " - get /" },
        .{ "/static/app.js", " - get /static/app.js" },
        .{ "/api/v1/home?span=6&day=20000", " - get /api/v1/home?span=6&day=20000" },
        .{ "/api/v1/chart?search=Maria&day=1", " - get /api/v1/chart?search=***&day=1" },
        .{ "/api/v1/chart?search=", " - get /api/v1/chart?search=" },
        .{ "/a%0Aforged?b=%1B%26", " - get /a%0Aforged?b=%1B%26" },
    };
    for (cases) |case| {
        sink.clear();
        try ask(case[0]);
        // The server made by `ask` logs its own creation first.
        try std.testing.expectEqual(2, sink.count());
        try std.testing.expect(std.mem.endsWith(u8, sink.line(0), " - server initializing"));
        try std.testing.expect(std.mem.endsWith(u8, sink.line(1), case[1]));
    }
}

test "above debug the URLs stay out of the log" {
    const memory_channel = @import("commons/logger/memory_channel.zig");
    var sink = memory_channel.MemoryChannel.init(std.testing.allocator);
    defer sink.deinit();
    logger.setChannel(sink.channel());
    defer logger.deinit();
    logger.setLevel(.info);
    try ask("/extrato");
    try std.testing.expectEqual(0, sink.count());
}
