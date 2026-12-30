const std = @import("std");
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;

const http = @import("protocol/http.zig");
const web = @import("web.zig");
const answers = @import("web/filter/static_files/answer.zig");
const static_files = @import("web/filter/static_files/static_files.zig");

const files = [_]web.filter.StaticFile{
    .{ .name = "app.js", .bytes = "run();", .etag = "\"js1\"" },
    .{ .name = "font/sans.ttf", .bytes = "TTF", .etag = "\"ttf1\"" },
    .{ .name = "index.html", .bytes = "<main></main>", .etag = "\"page1\"" },
    .{ .name = "img/coin.png", .bytes = "PNG", .etag = "\"png1\"" },
};

/// What comes after the files: the API, here a plain 200 with `next`.
fn rest(_: ?*anyopaque, _: std.mem.Allocator, _: *http.Request) anyerror!http.Response {
    return http.Response.init(.ok, "next");
}

/// The whole answer (head and body) of `served` to a raw request.
fn answer(served: *web.filter.StaticFiles, text: []const u8, out: *std.Io.Writer.Allocating) !void {
    const filters = [_]http.Filter{served.filter()};
    var server = http.Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = rest }, .filters = &filters });
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var reader = std.Io.Reader.fixed(text);
    _ = try server.exchange(arena.allocator(), &reader, &out.writer);
}

fn expectAnswer(served: *web.filter.StaticFiles, text: []const u8, needles: []const []const u8, absent: []const []const u8) !void {
    var out = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer out.deinit();
    try answer(served, text, &out);
    for (needles) |needle| {
        if (std.mem.find(u8, out.written(), needle) == null) {
            std.debug.print("missing \"{s}\" in:\n{s}\n", .{ needle, out.written() });
            return error.TestExpectedEqual;
        }
    }
    for (absent) |needle| {
        if (std.mem.find(u8, out.written(), needle) != null) {
            std.debug.print("unexpected \"{s}\" in:\n{s}\n", .{ needle, out.written() });
            return error.TestUnexpectedResult;
        }
    }
}

test "a file under the prefix goes with its type, its tag and no-cache" {
    var served: web.filter.StaticFiles = .{ .files = &files };
    try expectAnswer(&served, "GET /static/app.js HTTP/1.1\r\n\r\n", &.{
        "HTTP/1.1 200 OK\r\n",                 "content-type: text/javascript; charset=UTF-8\r\n",
        "etag: \"js1\"\r\n",                   "cache-control: no-cache\r\n",
        "x-content-type-options: nosniff\r\n", "run();",
    }, &.{"content-security-policy"});
    try expectAnswer(&served, "GET /static/img/coin.png HTTP/1.1\r\n\r\n", &.{ "content-type: image/png\r\n", "PNG" }, &.{});
    try expectAnswer(&served, "GET /static/font/sans.ttf HTTP/1.1\r\n\r\n", &.{ "content-type: font/ttf\r\n", "TTF" }, &.{});
}

test "HEAD answers the head of the file, without the body" {
    var served: web.filter.StaticFiles = .{ .files = &files };
    try expectAnswer(&served, "HEAD /static/app.js HTTP/1.1\r\n\r\n", &.{ "HTTP/1.1 200 OK\r\n", "etag: \"js1\"\r\n" }, &.{"run();"});
}

test "the address of a screen answers the page, which may load only from the server" {
    var served: web.filter.StaticFiles = .{ .files = &files, .passthrough = &.{"/api"} };
    const page = [_][]const u8{
        "HTTP/1.1 200 OK\r\n",                                                         "content-type: text/html; charset=UTF-8\r\n",
        "content-security-policy: " ++ web.filter.content_security_policy ++ "\r\n", "<main></main>",
    };
    try expectAnswer(&served, "GET / HTTP/1.1\r\n\r\n", &page, &.{});
    try expectAnswer(&served, "GET /extrato HTTP/1.1\r\n\r\n", &page, &.{});
    try expectAnswer(&served, "GET /projetos/42/itens?x=1 HTTP/1.1\r\n\r\n", &page, &.{});
    try expectAnswer(&served, "GET /static/index.html HTTP/1.1\r\n\r\n", &page, &.{});
}

test "the API, other methods and files out of the prefix go on" {
    var served: web.filter.StaticFiles = .{ .files = &files, .passthrough = &.{"/api"} };
    try expectAnswer(&served, "GET /api/v1/ledgers HTTP/1.1\r\n\r\n", &.{"next"}, &.{});
    try expectAnswer(&served, "POST /static/app.js HTTP/1.1\r\ncontent-length: 0\r\n\r\n", &.{"next"}, &.{"run();"});
    try expectAnswer(&served, "DELETE /extrato HTTP/1.1\r\n\r\n", &.{"next"}, &.{});
    try expectAnswer(&served, "GET /favicon.ico HTTP/1.1\r\n\r\n", &.{"next"}, &.{});
}

test "without a page, the address of a screen goes on too" {
    var served: web.filter.StaticFiles = .{ .files = &files, .shell = null };
    try expectAnswer(&served, "GET /extrato HTTP/1.1\r\n\r\n", &.{"next"}, &.{});
}

test "a name that is not on the list is not found" {
    var served: web.filter.StaticFiles = .{ .files = &files };
    try expectAnswer(&served, "GET /static/nope.js HTTP/1.1\r\n\r\n", &.{"HTTP/1.1 404 Not Found\r\n"}, &.{"next"});
    try expectAnswer(&served, "GET /static/../app.js HTTP/1.1\r\n\r\n", &.{"HTTP/1.1 404 Not Found\r\n"}, &.{"run();"});
}

test "the tag the browser has answers 304, with no body" {
    var served: web.filter.StaticFiles = .{ .files = &files };
    const unchanged = [_][]const u8{ "HTTP/1.1 304 Not Modified\r\n", "etag: \"js1\"\r\n", "cache-control: no-cache\r\n" };
    try expectAnswer(&served, "GET /static/app.js HTTP/1.1\r\nif-none-match: \"js1\"\r\n\r\n", &unchanged, &.{ "run();", "content-type" });
    try expectAnswer(&served, "GET /static/app.js HTTP/1.1\r\nif-none-match: \"x\", W/\"js1\"\r\n\r\n", &unchanged, &.{"run();"});
    try expectAnswer(&served, "GET /static/app.js HTTP/1.1\r\nif-none-match: *\r\n\r\n", &unchanged, &.{"run();"});
    try expectAnswer(&served, "GET /static/app.js HTTP/1.1\r\nif-none-match: \"old\"\r\n\r\n", &.{ "HTTP/1.1 200 OK\r\n", "run();" }, &.{});
}

test "the tags of If-None-Match" {
    try expect(!answers.matches(null, "\"a\""));
    try expect(!answers.matches("", "\"a\""));
    try expect(answers.matches(" \"b\" ,\t\"a\"", "\"a\""));
    try expect(answers.matches("W/\"a\"", "\"a\""));
    try expect(!answers.matches("W/\"b\"", "\"a\""));
}

test "a screen is an address whose last segment has no dot" {
    try expect(static_files.screen("/"));
    try expect(static_files.screen("/extrato"));
    try expect(static_files.screen("extrato"));
    try expect(static_files.screen("/v1.2/extrato"));
    try expect(!static_files.screen("/favicon.ico"));
    try expect(!static_files.screen("app.js"));
}

test "a safe name stays inside the directory" {
    try expect(static_files.safe("app.js"));
    try expect(static_files.safe("img/coin.png"));
    try expect(static_files.safe("a..b/c"));
    try expect(!static_files.safe(""));
    try expect(!static_files.safe("/etc/passwd"));
    try expect(!static_files.safe("img\\coin.png"));
    try expect(!static_files.safe("a\x00b"));
    try expect(!static_files.safe("../x"));
    try expect(!static_files.safe("img/../../x"));
    try expect(!static_files.safe("img/.."));
}

test "the type goes by the extension" {
    try equalText("text/html; charset=UTF-8", answers.contentType("index.html"));
    try equalText("text/css; charset=UTF-8", answers.contentType("a/b.css"));
    try equalText("application/manifest+json", answers.contentType("site.webmanifest"));
    try equalText("font/woff2", answers.contentType("f.woff2"));
    try equalText("application/octet-stream", answers.contentType("README"));
}

test "in development the files come from the directory, read on each request, and the list has the rest" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    try tmp.dir.writeFile(io, .{ .sub_path = "app.js", .data = "disk();" });
    try tmp.dir.writeFile(io, .{ .sub_path = "index.html", .data = "<p>disk</p>" });
    try tmp.dir.createDir(io, "img", .default_dir);

    var served: web.filter.StaticFiles = .{ .files = &files, .directory = .{ .dir = tmp.dir, .io = io } };
    try expectAnswer(&served, "GET /static/app.js HTTP/1.1\r\n\r\n", &.{ "HTTP/1.1 200 OK\r\n", "etag: \"", "disk();" }, &.{ "run();", "\"js1\"" });
    try expectAnswer(&served, "GET /extrato HTTP/1.1\r\n\r\n", &.{"<p>disk</p>"}, &.{});
    try tmp.dir.writeFile(io, .{ .sub_path = "app.js", .data = "changed();" });
    try expectAnswer(&served, "GET /static/app.js HTTP/1.1\r\n\r\n", &.{"changed();"}, &.{});

    // Not on the disk: the list has it (the files the binary writes itself).
    try expectAnswer(&served, "GET /static/img/coin.png HTTP/1.1\r\n\r\n", &.{ "HTTP/1.1 200 OK\r\n", "\"png1\"", "PNG" }, &.{});

    const missing = [_][]const u8{"HTTP/1.1 404 Not Found\r\n"};
    try expectAnswer(&served, "GET /static/img/other.png HTTP/1.1\r\n\r\n", &missing, &.{});
    try expectAnswer(&served, "GET /static/img HTTP/1.1\r\n\r\n", &missing, &.{});
    try expectAnswer(&served, "GET /static/app.js/x HTTP/1.1\r\n\r\n", &missing, &.{});
    try expectAnswer(&served, "GET /static/../app.js HTTP/1.1\r\n\r\n", &missing, &.{});
}

test "the same bytes have the same tag in development, and other bytes another" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const first = try static_files.tag(arena.allocator(), "abc");
    try equalText(first, try static_files.tag(arena.allocator(), "abc"));
    try expect(!std.mem.eql(u8, first, try static_files.tag(arena.allocator(), "abd")));
    try expect(first.len == 18 and first[0] == '"' and first[17] == '"');
}

test "in development the CSS of a sheet is compiled on each request, and one that is wrong fails it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    try tmp.dir.writeFile(io, .{ .sub_path = "app.scss", .data = "@use 'look'; a { b: look.$gap * 2; }" });
    try tmp.dir.writeFile(io, .{ .sub_path = "_look.scss", .data = "$gap: 4px;" });
    var served: web.filter.StaticFiles = .{ .files = &files, .directory = .{ .dir = tmp.dir, .io = io } };
    try expectAnswer(&served, "GET /static/app.css HTTP/1.1\r\n\r\n", &.{ "text/css", "b: 8px;" }, &.{});
    try tmp.dir.writeFile(io, .{ .sub_path = "_look.scss", .data = "$gap: 5px;" });
    try expectAnswer(&served, "GET /static/app.css HTTP/1.1\r\n\r\n", &.{"b: 10px;"}, &.{});

    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try tmp.dir.writeFile(io, .{ .sub_path = "_look.scss", .data = "$gap: ;" });
    try std.testing.expectError(error.Syntax, served.find(arena.allocator(), "app.css"));
}

test "a file larger than the limit fails the request" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    try tmp.dir.writeFile(io, .{ .sub_path = "big.js", .data = "0123456789" });
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const served: web.filter.StaticFiles = .{ .directory = .{ .dir = tmp.dir, .io = io, .max_size = 4 } };
    try std.testing.expectError(error.StreamTooLong, served.find(arena.allocator(), "big.js"));
}
