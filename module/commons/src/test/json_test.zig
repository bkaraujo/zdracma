const std = @import("std");

const json = @import("lang/json.zig");
const serializer = @import("serializer.zig");

fn parse(arena: *std.heap.ArenaAllocator, text: []const u8) !?serializer.Value {
    return json.parse(arena.allocator(), text);
}

fn roundTrip(text: []const u8, pretty: bool, expected: []const u8) !void {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const doc = (try parse(&arena, text)).?;
    try std.testing.expectEqualStrings(expected, try json.write(arena.allocator(), doc, pretty));
}

fn invalid(text: []const u8) !void {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectError(error.Syntax, parse(&arena, text));
}

test "an empty text is an empty document" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(null, try parse(&arena, "  \n"));
}

test "scalars" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(-12, (try parse(&arena, "-12")).?.int);
    try std.testing.expectEqual(1.5e3, (try parse(&arena, " 1.5e3 ")).?.float);
    try std.testing.expect((try parse(&arena, "true")).?.boolean);
    try std.testing.expect(!(try parse(&arena, "false")).?.boolean);
    try std.testing.expectEqual(serializer.Value.null, (try parse(&arena, "null")).?);
    try std.testing.expectEqualStrings("hi", (try parse(&arena, "\"hi\"")).?.string);
}

test "objects and arrays" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const doc = (try parse(&arena, " {\"a\": [1, 2.5, {}], \"b\" : {\"c\": []}, \"a\": 3} ")).?;
    try std.testing.expectEqual(3, doc.get("a").?.int);
    try std.testing.expectEqual(0, doc.get("b").?.get("c").?.list.len);
}

test "string escapes" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const doc = (try parse(&arena, "\"a\\\"\\\\\\/\\n\\r\\t\\b\\f\\u00e9\\ud83d\\ude00z\"")).?;
    try std.testing.expectEqualStrings("a\"\\/\n\r\t\x08\x0c\u{e9}\u{1F600}z", doc.string);
}

test "invalid text gives a syntax error" {
    const bad = [_][]const u8{
        "{", "[1", "[1 2]", "{\"a\" 1}", "{\"a\": 1 \"b\": 2}", "{1: 2}", "tru", "nul", "fals", "\"abc", "\"\\q\"",
        "\"\\u12\"", "\"\\uzzzz\"", "\"\\ud800\\u0041\"", "1 2", "-", "1e", "@", "{\"a\":", "\"\\ud800\\", "\"\\ud800\\u00", "\"a\\n", "\"\\udc00\"",
    };
    for (bad) |text| try invalid(text);
}

test "writes compact and pretty" {
    try roundTrip("{\"a\":[1,2],\"b\":{},\"c\":[]}", false, "{\"a\":[1,2],\"b\":{},\"c\":[]}");
    try roundTrip("{\"a\":[1,2],\"b\":{},\"c\":[]}", true, "{\n  \"a\": [\n    1,\n    2\n  ],\n  \"b\": {},\n  \"c\": []\n}");
    try roundTrip("[true,null,\"x\",1.5]", false, "[true,null,\"x\",1.5]");
}

test "writing escapes text" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const text = try json.write(arena.allocator(), "q\"\\\n\r\t\x01\x0b é", false);
    try std.testing.expectEqualStrings("\"q\\\"\\\\\\n\\r\\t\\u0001\\u000b é\"", text);
}

test "writing zig values, with no inf or nan" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("[null,null,false]", try json.write(a, .{ std.math.inf(f64), std.math.nan(f64), false }, false));
    try std.testing.expectEqualStrings("{\"n\":4}", try json.write(a, .{ .n = 4 }, false));
}

test "printers refuse events out of order" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var printer = json.Printer.init(arena.allocator(), false);
    try std.testing.expectError(error.OutOfOrder, printer.endMap());
    try std.testing.expectError(error.OutOfOrder, printer.key("a"));
}

test "running out of memory is reported" {
    try std.testing.expectError(error.OutOfMemory, json.write(std.testing.failing_allocator, .{ .a = 1 }, true));
    try std.testing.expectError(error.OutOfMemory, json.parse(std.testing.failing_allocator, "\"a\\n\""));
}

test "maps and lists go only so deep" {
    const depth = @import("serializer.zig").max_depth;
    const nested = @import("nested_text.zig").nested;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expect(try parse(&arena, try nested(a, depth, "[", "1", "]")) != null);
    try invalid(try nested(a, depth + 1, "[", "1", "]"));
    try invalid(try nested(a, depth + 1, "{\"a\":", "1", "}"));
}
