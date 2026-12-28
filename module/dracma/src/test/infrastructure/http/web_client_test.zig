const std = @import("std");
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;

const message = @import("commons/protocol/http/message.zig");
const web_client = @import("infrastructure/http/server/web_client.zig");

fn api(_: ?*anyopaque, _: std.mem.Allocator, _: *message.Request) anyerror!message.Response {
    return message.Response.init(.ok, "api");
}

/// The body of the answer to a raw request, through the web client and then a stand-in for the API.
fn body(arena: std.mem.Allocator, text: []const u8) ![]const u8 {
    var served = web_client.of(null);

    const server_mod = @import("commons/protocol/http/server.zig");
    const filters = [_]server_mod.Filter{served.filter()};
    var server = server_mod.Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = api }, .filters = &filters });
    var out = std.Io.Writer.Allocating.init(arena);
    var reader = std.Io.Reader.fixed(text);
    _ = try server.exchange(arena, &reader, &out.writer);
    const head_end = std.mem.find(u8, out.written(), "\r\n\r\n") orelse return error.NoHead;
    return out.written()[head_end + 4 ..];
}

test "the binary carries the files of the web client, sorted, each with its tag" {
    try expect(web_client.files.len >= 4);
    for (web_client.files[1..], 0..) |file, previous| {
        try expect(std.mem.order(u8, web_client.files[previous].name, file.name) == .lt);
    }
    for (web_client.files) |file| {
        try expect(file.bytes.len > 0);
        try equalText("\"", file.etag[0..1]);
        try std.testing.expectEqual(34, file.etag.len);
    }
}

test "the server hands the page at the address of a screen, and the scripts under /static" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const page = try body(arena.allocator(), "GET /extrato HTTP/1.1\r\n\r\n");
    try expect(std.mem.find(u8, page, "/static/jquery-3.7.1.min.js") != null);
    try expect(std.mem.find(u8, page, "/static/app.js") != null);
    try equalText(page, try body(arena.allocator(), "GET / HTTP/1.1\r\n\r\n"));
    const jquery = try body(arena.allocator(), "GET /static/jquery-3.7.1.min.js HTTP/1.1\r\n\r\n");
    try expect(std.mem.startsWith(u8, jquery, "/*! jQuery v3.7.1"));
}

test "the API is not the web client's" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try equalText("api", try body(arena.allocator(), "GET /api/v1/ledgers HTTP/1.1\r\n\r\n"));
    try equalText("api", try body(arena.allocator(), "POST /api/v1/sessions HTTP/1.1\r\ncontent-length: 0\r\n\r\n"));
}

test "the messages of the API go to the browser as wire.js, from the structs the server encodes" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const wire = try body(arena.allocator(), "GET /static/wire.js HTTP/1.1\r\n\r\n");
    const expected = [_][]const u8{
        "const Wire = Object.freeze({",
        "Credentials: {fields: [\n            [1, \"login\", \"string\", \"\", null],",
        "Role: {values: {none: 0, owner: 1, editor: 2, reader: 3}},",
        "[1, \"id\", \"bytes\", \"\", 16],",
        "[3, \"role\", \"enum\", \"\", \"Role\"],",
        "[1, \"items\", \"message\", \"repeated\", \"Ledger\"],",
        "[4, \"sent\", \"sint32\", \"\", null],",
        "{oneof: \"change\", optional: true, members: [",
        "[30, \"transaction_held\", \"message\", \"\", \"Transaction\"],",
        "[1, \"roots\", \"bytes\", \"repeated\", 16],",
    };
    for (expected) |needle| {
        if (std.mem.find(u8, wire, needle) == null) {
            std.debug.print("missing \"{s}\" in wire.js\n", .{needle});
            return error.TestExpectedEqual;
        }
    }
}

test "the messages of the business go to the browser as messages.js, by key" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const messages = try body(arena.allocator(), "GET /static/messages.js HTTP/1.1\r\n\r\n");
    try expect(std.mem.startsWith(u8, messages, "\"use strict\";"));
    try expect(std.mem.find(u8, messages, "\"access.sign_in.refused\": \"CPF ou senha não conferem.\",") != null);
    try expect(std.mem.find(u8, messages, "\"account.name.duplicate\": \"A categoria \\\"{name}\\\" já existe neste grupo\",") != null);
}

test "the address of the web client is one a browser on this machine opens" {
    const cases = [_]struct { []const u8, []const u8 }{
        .{ "127.0.0.1", "http://127.0.0.1:5000" },
        .{ "0.0.0.0", "http://localhost:5000" },
        .{ "::", "http://localhost:5000" },
        .{ "::1", "http://[::1]:5000" },
    };
    for (cases) |case| {
        var out: [64]u8 = undefined;
        try std.testing.expectEqualStrings(case[1], try web_client.url(&out, case[0], 5000));
    }
}

test "the screens whose values depend on today send the browser's" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const asked = [_]struct { []const u8, usize }{ .{ "home", 1 }, .{ "chart", 1 }, .{ "evolution", 2 }, .{ "net_worth", 1 } };
    for (asked) |each| {
        const request = try std.fmt.allocPrint(arena.allocator(), "GET /static/{s}.js HTTP/1.1\r\n\r\n", .{each[0]});
        const script = try body(arena.allocator(), request);
        try std.testing.expectEqual(each[1], std.mem.count(u8, script, "day: String(Days.today())}"));
    }
}
