const std = @import("std");

const logger = @import("commons/logger.zig");
const message = @import("commons/protocol/http/message.zig");

fn api(_: ?*anyopaque, _: std.mem.Allocator, _: *message.Request) anyerror!message.Response {
    return message.Response.init(.ok, "api");
}

fn failing(_: ?*anyopaque, _: std.mem.Allocator, _: *message.Request) anyerror!message.Response {
    return error.Broken;
}

/// Sends a request for `target` through the filter to `call`; what is answered must end in `ending`.
fn askOf(call: @FieldType(@import("commons/protocol/http/server.zig").Handler, "call"), target: []const u8, ending: []const u8) !void {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();

    const server_mod = @import("commons/protocol/http/server.zig");

    const request_log = @import("infrastructure/http/server/request_log.zig");
    const filters = [_]server_mod.Filter{request_log.filter};
    var server = server_mod.Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = call }, .filters = &filters });
    var out = std.Io.Writer.Allocating.init(arena.allocator());
    var reader = std.Io.Reader.fixed(try std.fmt.allocPrint(arena.allocator(), "GET {s} HTTP/1.1\r\n\r\n", .{target}));
    _ = try server.exchange(arena.allocator(), &reader, &out.writer);
    try std.testing.expect(std.mem.endsWith(u8, out.written(), ending));
}

/// Asks for `target`; the answer must be the one of the handler.
fn ask(target: []const u8) !void {
    try askOf(api, target, "\r\n\r\napi");
}

/// `line` ends in `said` and the time taken; without the time where the stopwatches do not measure.
fn expectTimed(line: []const u8, said: []const u8) !void {
    const enabled = @import("commons/clock.zig").enabled;
    if (!enabled) return std.testing.expect(std.mem.endsWith(u8, line, said));
    try std.testing.expect(std.mem.endsWith(u8, line, " us"));
    const cut = std.mem.lastIndexOf(u8, line, " in ").?;
    try std.testing.expect(std.mem.endsWith(u8, line[0..cut], said));
    _ = try std.fmt.parseInt(u63, line[cut + " in ".len .. line.len - " us".len], 10);
}

test "each URL asked goes to the log at debug, on one line, with its time and without what was searched" {
    const memory_channel = @import("commons/logger/memory_channel.zig");
    var sink = memory_channel.MemoryChannel.init(std.testing.allocator);
    defer sink.deinit();
    logger.setChannel(sink.channel());
    defer logger.deinit();
    logger.setLevel(.debug);

    const cases = [_]struct { []const u8, []const u8 }{
        .{ "/", " - GET /" },
        .{ "/static/app.js", " - GET /static/app.js" },
        .{ "/api/v1/home?span=6&day=20000", " - GET /api/v1/home?span=6&day=20000" },
        .{ "/api/v1/chart?search=Maria&day=1", " - GET /api/v1/chart?search=***&day=1" },
        .{ "/api/v1/chart?search=", " - GET /api/v1/chart?search=" },
        .{ "/a%0Aforged?b=%1B%26", " - GET /a%0Aforged?b=%1B%26" },
    };
    for (cases) |case| {
        sink.clear();
        try ask(case[0]);
        // The server made by `ask` logs its own creation first.
        try std.testing.expectEqual(2, sink.count());
        try std.testing.expect(std.mem.endsWith(u8, sink.line(0), " - server initializing"));
        try expectTimed(sink.line(1), case[1]);
    }
}

test "a request that fails goes to the log too, with its time" {
    const memory_channel = @import("commons/logger/memory_channel.zig");
    var sink = memory_channel.MemoryChannel.init(std.testing.allocator);
    defer sink.deinit();
    logger.setChannel(sink.channel());
    defer logger.deinit();
    logger.setLevel(.debug);
    try askOf(failing, "/broken", "\r\n\r\n");
    try expectTimed(sink.line(1), " - GET /broken");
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
