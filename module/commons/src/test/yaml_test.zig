const std = @import("std");

const yaml = @import("lang/yaml.zig");
const serializer = @import("serializer.zig");

const Empty = struct {};

fn parse(arena: *std.heap.ArenaAllocator, text: []const u8) !serializer.Value {
    return (try yaml.parse(arena.allocator(), text)).?;
}

fn expectInvalid(text: []const u8) !void {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    std.testing.expectError(error.Syntax, yaml.parse(arena.allocator(), text)) catch |err| {
        std.debug.print("accepted: {s}\n", .{text});
        return err;
    };
}

fn expectWritten(value: anytype, expected: []const u8) !void {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqualStrings(expected, try yaml.write(arena.allocator(), value));
}

test "empty documents" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(null, try yaml.parse(arena.allocator(), ""));
    try std.testing.expectEqual(null, try yaml.parse(arena.allocator(), "---\n# only a comment\n\n"));
}

test "an escaped quote does not end the quotes: what comes after a # inside them is text" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const doc = try parse(&arena,
        \\double: "a \" # b" # comment
        \\single: 'a '' # b' # comment
        \\'it''s: a': 1 # comment
        \\end: "a \\" # comment
    );
    try std.testing.expectEqualStrings("a \" # b", doc.get("double").?.string);
    try std.testing.expectEqualStrings("a ' # b", doc.get("single").?.string);
    try std.testing.expectEqual(1, doc.get("it's: a").?.int);
    try std.testing.expectEqualStrings("a \\", doc.get("end").?.string);
}

test "mappings and nesting" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const doc = try parse(&arena,
        \\---
        \\# configuration
        \\server:
        \\  host: example.com   # trailing
        \\  port: 8080
        \\  tls:
        \\    enabled: true
        \\name: "a: b # c"
        \\other: 'it''s'
        \\empty:
        \\"quoted key": 1
        \\'single': 2
    );
    try std.testing.expectEqualStrings("example.com", doc.get("server").?.get("host").?.string);
    try std.testing.expectEqual(8080, doc.get("server").?.get("port").?.int);
    try std.testing.expect(doc.get("server").?.get("tls").?.get("enabled").?.boolean);
    try std.testing.expectEqualStrings("a: b # c", doc.get("name").?.string);
    try std.testing.expectEqualStrings("it's", doc.get("other").?.string);
    try std.testing.expectEqual(serializer.Value.null, doc.get("empty").?);
    try std.testing.expectEqual(1, doc.get("quoted key").?.int);
    try std.testing.expectEqual(2, doc.get("single").?.int);
}

test "sequences" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const doc = try parse(&arena,
        \\same:
        \\- a
        \\- b
        \\deeper:
        \\  - 1
        \\  -
        \\    - x
        \\  - - y
        \\    - z
        \\  - name: ana
        \\    age: 3
        \\  - |
        \\    text
        \\  -
        \\none: [ ]
    );
    try std.testing.expectEqual(2, doc.get("same").?.list.len);
    const deeper = doc.get("deeper").?.list;
    try std.testing.expectEqual(1, deeper[0].int);
    try std.testing.expectEqualStrings("x", deeper[1].list[0].string);
    try std.testing.expectEqualStrings("z", deeper[2].list[1].string);
    try std.testing.expectEqualStrings("ana", deeper[3].get("name").?.string);
    try std.testing.expectEqual(3, deeper[3].get("age").?.int);
    try std.testing.expectEqualStrings("text\n", deeper[4].string);
    try std.testing.expectEqual(serializer.Value.null, deeper[5]);
    try std.testing.expectEqual(0, doc.get("none").?.list.len);
}

test "a document can be flow, a sequence or a scalar" {
    var flow_arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer flow_arena.deinit();
    try std.testing.expectEqual(2, (try parse(&flow_arena, "[1, 2]")).list.len);
    try std.testing.expectEqual(1, (try parse(&flow_arena, "{a: 1}")).get("a").?.int);
    try std.testing.expectEqual(serializer.Value.null, (try parse(&flow_arena, "a:")).get("a").?);
    try std.testing.expectEqual(1, (try parse(&flow_arena, "\"a\\\"b\": 1")).get("a\"b").?.int);
    try std.testing.expect((try parse(&flow_arena, "s: 0o9")).get("s").? == .string);
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(2, (try parse(&arena, "- a\n- b\n")).list.len);
    try std.testing.expectEqual(5, (try parse(&arena, "5")).int);
}

test "scalars follow the core schema" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const doc = try parse(&arena,
        \\n1: null
        \\n2: ~
        \\n3: Null
        \\t1: true
        \\t2: False
        \\i1: -12
        \\i2: +7
        \\i3: 0x1F
        \\i4: 0o17
        \\f1: 1.5
        \\f2: -2e3
        \\f3: .inf
        \\f4: -.INF
        \\f5: .nan
        \\f6: +.inf
        \\s1: 1.2.3
        \\s2: 0xZZ
        \\s3: 12abc
        \\s4: -
        \\s5: hello world
        \\s6: 99999999999999999999
        \\s7: e
    );
    try std.testing.expectEqual(serializer.Value.null, doc.get("n3").?);
    try std.testing.expect(doc.get("t1").?.boolean);
    try std.testing.expect(!doc.get("t2").?.boolean);
    try std.testing.expectEqual(-12, doc.get("i1").?.int);
    try std.testing.expectEqual(7, doc.get("i2").?.int);
    try std.testing.expectEqual(31, doc.get("i3").?.int);
    try std.testing.expectEqual(15, doc.get("i4").?.int);
    try std.testing.expectEqual(1.5, doc.get("f1").?.float);
    try std.testing.expectEqual(-2000.0, doc.get("f2").?.float);
    try std.testing.expect(std.math.isInf(doc.get("f3").?.float));
    try std.testing.expect(doc.get("f4").?.float < 0);
    try std.testing.expect(std.math.isNan(doc.get("f5").?.float));
    try std.testing.expect(doc.get("f6").?.float > 0);
    try std.testing.expect(doc.get("s6").? == .float);
    for ([_][]const u8{ "s1", "s2", "s3", "s4", "s5", "s7" }) |name| {
        try std.testing.expect(doc.get(name).? == .string);
    }
}

test "flow collections and quoted scalars" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const doc = try parse(&arena,
        \\list: [a, 1, "b, c", 'd', [x, y], {k: v}]
        \\map: {a: 1, "b": 2, 'c': [3], d: {}}
        \\esc: "t\tn\nq\"b\\s\/\0\a\e\b\f\r\x41\u00e9\ "
        \\one: "x" # c
    );
    const list = doc.get("list").?.list;
    try std.testing.expectEqual(6, list.len);
    try std.testing.expectEqualStrings("b, c", list[2].string);
    try std.testing.expectEqualStrings("y", list[4].list[1].string);
    try std.testing.expectEqualStrings("v", list[5].get("k").?.string);
    try std.testing.expectEqual(3, doc.get("map").?.get("c").?.list[0].int);
    try std.testing.expectEqual(0, doc.get("map").?.get("d").?.map.len);
    try std.testing.expectEqualStrings("t\tn\nq\"b\\s/\x00\x07\x1b\x08\x0c\rA\u{e9} ", doc.get("esc").?.string);
}

test "block scalars" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const doc = try parse(&arena,
        \\lit: |
        \\  one
        \\    two
        \\
        \\  three
        \\
        \\strip: |-
        \\  a
        \\  b
        \\keep: |+
        \\  a
        \\
        \\
        \\fold: >
        \\  a
        \\  b
        \\
        \\  c
        \\foldstrip: >-
        \\  x
        \\  y
        \\none: |
        \\last: 1
    );
    try std.testing.expectEqualStrings("one\n  two\n\nthree\n", doc.get("lit").?.string);
    try std.testing.expectEqualStrings("a\nb", doc.get("strip").?.string);
    try std.testing.expectEqualStrings("a\n\n\n", doc.get("keep").?.string);
    try std.testing.expectEqualStrings("a b\nc\n", doc.get("fold").?.string);
    try std.testing.expectEqualStrings("x y", doc.get("foldstrip").?.string);
    try std.testing.expectEqualStrings("", doc.get("none").?.string);
    try std.testing.expectEqual(1, doc.get("last").?.int);
}

test "a block scalar at the end of the text" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const doc = try parse(&arena, "text: |\n  a\n  b\n\n");
    try std.testing.expectEqualStrings("a\nb\n", doc.get("text").?.string);
    const empty = try parse(&arena, "text: |\n");
    try std.testing.expectEqualStrings("", empty.get("text").?.string);
}

test "unsupported or invalid text gives a syntax error" {
    const bad = [_][]const u8{
        "a: 1\na: 2", "\"abc: 1", "a: \"\\uZZZZ\"", "a: &x 1", "a: *x", "a: !tag x", "%YAML 1.2\n---\na: 1", "? a\n: b", "a: 1\n---\nb: 2", "\ta: 1", "a:\n\tb: 1",
        "a: [1, 2", "a: {b 1}", "a: {b: 1", "a: \"open", "a: 'open", "a: \"\\q\"", "a: \"\\u12\"", "a: \"\\", "a: \"\\uD800\"",
        "a: |x\n  t", "a: |-+\n  t", "a: b: c", "a: [1] x", "  a: 1\nb: 2", "a: 1\n  b: 2", "- a\n  - b", "- a\nb: 1", "a: 1\n- b", "x\ny: 1",
        "a: @x", "&x: 1", "\"k\" x: 1", "a: |\n    1\n  2\n  3", "a: {&x: 1}", "a: [*x]", "a: [|]",
    };
    for (bad) |text| try expectInvalid(text);
}

test "the error says the line" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var emitter: yaml.Emitter = .{ .source = "a: 1\nb: 2\nb: 3\n", .a = arena.allocator() };
    var builder = serializer.TreeProcessor.init(arena.allocator(), .replace);
    try std.testing.expectError(error.Syntax, emitter.emit(builder.processor()));
    try std.testing.expectEqual(3, emitter.position);
}

test "writes block style" {
    try expectWritten(.{ .a = 1, .b = .{ 1, 2 }, .c = .{ .d = "x" }, .e = [_]u8{}, .f = Empty{} },
        \\a: 1
        \\b:
        \\  - 1
        \\  - 2
        \\c:
        \\  d: x
        \\e: []
        \\f: {}
        \\
    );
    try expectWritten(.{ .g = .{ .{ .h = 1, .i = 2 }, .{3}, Empty{}, [_]u8{}, "s" } },
        \\g:
        \\  - h: 1
        \\    i: 2
        \\  - - 3
        \\  - {}
        \\  - []
        \\  - s
        \\
    );
    try expectWritten(.{ 1, 2 }, "- 1\n- 2\n");
    try expectWritten(Empty{}, "{}\n");
    try expectWritten(7, "7\n");
}

test "writes scalars, quoting what plain would misread" {
    try expectWritten(.{
        .a = null, .b = true, .c = false, .d = 2.5, .e = 3.0, .f = std.math.inf(f64), .g = -std.math.inf(f64), .h = std.math.nan(f64),
        .s1 = "true", .s2 = "12", .s3 = "", .s4 = "a: b", .s5 = "- x", .s6 = "a #b", .s7 = "end:", .s8 = "l1\nl2\t\"q\"\\\r\x01\x7f", .s9 = "plain text",
    },
        \\a: null
        \\b: true
        \\c: false
        \\d: 2.5
        \\e: 3.0
        \\f: .inf
        \\g: -.inf
        \\h: .nan
        \\s1: "true"
        \\s2: "12"
        \\s3: ""
        \\s4: "a: b"
        \\s5: "- x"
        \\s6: "a #b"
        \\s7: "end:"
        \\s8: "l1\nl2\t\"q\"\\\r\x01\x7f"
        \\s9: plain text
        \\
    );
}

test "a written document reads back" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const text = try yaml.write(a, .{ .name = "a: b", .items = .{ .{ .x = 1, .y = .{ 2, 3 } }, "t" }, .empty = Empty{} });
    const doc = (try yaml.parse(a, text)).?;
    try std.testing.expectEqualStrings("a: b", doc.get("name").?.string);
    try std.testing.expectEqual(3, doc.get("items").?.list[0].get("y").?.list[1].int);
    try std.testing.expectEqual(0, doc.get("empty").?.map.len);
}

test "a printer with no events has no text" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var p = yaml.Printer.init(arena.allocator());
    try std.testing.expectEqualStrings("", try p.text());
}

test "printers refuse events out of order" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var p = yaml.Printer.init(a);
    try std.testing.expectError(error.OutOfOrder, p.key("a"));
    try std.testing.expectError(error.OutOfOrder, p.endMap());
    try p.startMap();
    try std.testing.expectError(error.OutOfOrder, p.scalar(.null));
    try std.testing.expectError(error.OutOfOrder, p.startList());
    try std.testing.expectError(error.OutOfOrder, p.endList());
    try p.key("a");
    try std.testing.expectError(error.OutOfOrder, p.key("b"));
    try std.testing.expectError(error.OutOfOrder, p.endMap());
    try p.scalar(.null);
    try p.endMap();
    try std.testing.expectError(error.OutOfOrder, p.scalar(.null));
    try std.testing.expectError(error.OutOfOrder, p.startMap());
    var q = yaml.Printer.init(a);
    try q.scalar(.null);
    try std.testing.expectError(error.OutOfOrder, q.scalar(.null));
    var l = yaml.Printer.init(a);
    try l.startList();
    try std.testing.expectError(error.OutOfOrder, l.key("a"));
}

test "running out of memory is reported" {
    try std.testing.expectError(error.OutOfMemory, yaml.write(std.testing.failing_allocator, .{ .a = 1 }));
    try std.testing.expectError(error.OutOfMemory, yaml.parse(std.testing.failing_allocator, "a: 1"));
}

test "blocks and flow collections go only so deep" {
    const depth = @import("serializer.zig").max_depth;
    const nested = @import("nested_text.zig").nested;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expect(try yaml.parse(a, try nested(a, depth, "- ", "1", "")) != null);
    try std.testing.expect(try yaml.parse(a, try nested(a, depth, "[", "1", "]")) != null);
    for ([_][]const u8{
        try nested(a, depth + 1, "- ", "1", ""),
        try nested(a, depth, "- ", "a: 1", ""),
        try nested(a, depth + 1, "[", "1", "]"),
        try nested(a, depth + 1, "{a: ", "1", "}"),
    }) |text| try std.testing.expectError(error.Syntax, yaml.parse(a, text));
}
