//! The syntax of the objects of a PDF.
const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const refuses = std.testing.expectError;

const objects = @import("pdf/object/types.zig");
const Value = objects.Value;

fn parse(a: std.mem.Allocator, source: []const u8) objects.Error!Value {
    var parser: objects.Parser = .{ .a = a, .bytes = source };
    return parser.value();
}

test "reads each kind of value" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try equal(Value.null, try parse(a, "% a comment\nnull"));
    try equal(Value.null, try parse(a, "% a comment\r\n null"));
    try equal(true, (try parse(a, "true")).boolean);
    try equal(false, (try parse(a, "false")).boolean);
    try equal(@as(f64, -1.5), (try parse(a, "-1.5")).asNumber());
    try equalText("A B", (try parse(a, "/A#20B")).asName());
    try equalText("A#", (try parse(a, "/A#")).asName());
    try equalText("Tj", (try parse(a, "Tj")).word);
    try equalText("1.2.3", (try parse(a, "1.2.3")).word);
    try equalText("AB\x0c", (try parse(a, "<41 42 0C>")).asString());
    try equalText("\x41\x40", (try parse(a, "<414>")).asString());
    const array = (try parse(a, "[1 (x) /y]")).asArray();
    try equal(3, array.len);
    const dict = (try parse(a, "<< /K 1 /L << /M 2 >> >>")).asDict();
    try equal(@as(usize, 2), dict.get("L").asDict().get("M").asIndex());
    try equal(Value.null, dict.get("Z"));
}

test "reads the strings in parentheses" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try equalText("a(b)c", (try parse(a, "(a(b)c)")).asString());
    try equalText("\n\r\t\x08\x0c()\\q", (try parse(a, "(\\n\\r\\t\\b\\f\\(\\)\\\\\\q)")).asString());
    try equalText("abcd", (try parse(a, "(a\\\nb\\\r\nc\\\rd)")).asString());
    try equalText("A\x07x\x019", (try parse(a, "(\\101\\7x\\19)")).asString());
    try equalText("\x01", (try parse(a, "(\\1)")).asString());
    try refuses(error.Unreadable, parse(a, "(open"));
    try refuses(error.Unreadable, parse(a, "(\\"));
    try refuses(error.Unreadable, parse(a, "(\\1"));
}

test "tells a reference from two numbers" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const ref = (try parse(a, "12 3 R")).ref;
    try equal(@as(u32, 12), ref.number);
    try equal(@as(u16, 3), ref.generation);
    try equal(3, (try parse(a, "[1 2 3]")).asArray().len);
    try equal(3, (try parse(a, "[1 0 RG]")).asArray().len);
    try equal(3, (try parse(a, "[-1 0 R]")).asArray().len);
    try equal(3, (try parse(a, "[99999999999 0 R]")).asArray().len);
    try equal(1, (try parse(a, "[1 0 R]")).asArray().len);
    try equal(2, (try parse(a, "[/a 1]")).asArray().len);
}

test "refuses what is not of the syntax" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_][]const u8{ "", "[1", "<< 1 2 >>", "<4G>", "<41", "}", "/A#zz", &@as([70]u8, @splat('['))}) |source| {
        try refuses(error.Unreadable, parse(a, source));
    }
}

test "takes a value of another kind as empty" {
    const value: Value = .{ .boolean = true };
    try equal(@as(f64, 0), value.asNumber());
    try equalText("", value.asName());
    try equalText("", value.asString());
    try equal(0, value.asArray().len);
    try equal(0, value.asDict().entries.len);
    try equal(@as(usize, 0), (Value{ .number = -1 }).asIndex());
    try equal(@as(usize, 0), (Value{ .number = 1e12 }).asIndex());
    const stream: Value = .{ .stream = .{ .dict = .{ .entries = &.{.{ .key = "K", .value = .null }} }, .raw = "" } };
    try equal(1, stream.asDict().entries.len);
}
