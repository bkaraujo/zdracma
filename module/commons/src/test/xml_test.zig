const std = @import("std");

const xml = @import("lang/xml.zig");
const serializer = @import("serializer.zig");

const Empty = struct {};

fn expectInvalid(text: []const u8) !void {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectError(error.Syntax, xml.parse(arena.allocator(), text));
}

fn expectWritten(value: anytype, pretty: bool, expected: []const u8) !void {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqualStrings(expected, try xml.write(arena.allocator(), value, "root", pretty));
}

test "an empty text is an empty document" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(null, try xml.parse(arena.allocator(), " <!-- c --> "));
}

test "an element with only text is that text, an empty one is null" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("hi", (try xml.parse(a, "<a>hi</a>")).?.string);
    try std.testing.expectEqual(serializer.Value.null, (try xml.parse(a, "<a/>")).?);
    try std.testing.expectEqual(serializer.Value.null, (try xml.parse(a, "<a></a>")).?);
}

test "attributes, children and text become keys" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const text =
        \\<?xml version="1.0"?>
        \\<!-- note -->
        \\<n:doc xmlns:n="urn:x" id='7' n:kind="a&amp;b">
        \\  <?pi x?>
        \\  <name>Ana &lt;3 &#65;&#x42;</name>
        \\  <empty/>
        \\  <![CDATA[raw <b>]]> tail<!-- c -->
        \\</n:doc>
    ;
    const doc = (try xml.parse(arena.allocator(), text)).?;
    try std.testing.expectEqualStrings("7", doc.get("id").?.string);
    try std.testing.expectEqualStrings("a&b", doc.get("kind").?.string);
    try std.testing.expectEqualStrings("Ana <3 AB", doc.get("name").?.string);
    try std.testing.expectEqual(serializer.Value.null, doc.get("empty").?);
    try std.testing.expectEqualStrings("raw <b> tail", doc.get("value").?.string);
    try std.testing.expectEqual(null, doc.get("xmlns"));
}

test "repeated siblings become a list, a single one does not" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const doc = (try xml.parse(arena.allocator(), "<r><i>1</i><i>2</i><i>3</i><one>x</one></r>")).?;
    try std.testing.expectEqual(3, doc.get("i").?.list.len);
    try std.testing.expectEqualStrings("3", doc.get("i").?.list[2].string);
    try std.testing.expectEqualStrings("x", doc.get("one").?.string);
}

test "invalid text gives a syntax error" {
    const bad = [_][]const u8{
        "<a>", "<a></b>", "<a", "<a b>", "<a b=1/>", "<a b=\"1/>", "</a>", "text", "<a/><b/>", "<a>&nope;</a>", "<a>&amp</a>",
        "<a>&#xZZ;</a>", "<a>&#;</a>", "<a>&#xD800;</a>", "<!DOCTYPE a><a/>", "<a><!-- x</a>", "<?xml", "<a b=\"&bad;\"/>", "<>",
        "<a></a ", "<a>text", "<a><![CDATA[x</a>",
    };
    for (bad) |text| try expectInvalid(text);
}

test "writes elements, lists and escapes" {
    try expectWritten(.{ .a = 1, .b = "x<y&z>", .c = .{ true, 2.5, false }, .d = null }, false, "<root><a>1</a><b>x&lt;y&amp;z&gt;</b><c>true</c><c>2.5</c><c>false</c><d/></root>");
    try expectWritten("text", false, "<root>text</root>");
    try expectWritten(.{ 1, .{ 2, 3 }, .{ .k = 4 } }, false, "<root><item>1</item><item><item>2</item><item>3</item></item><item><k>4</k></item></root>");
    try expectWritten(.{ .m = Empty{}, .l = [_]u8{} }, false, "<root><m/></root>");
    try expectWritten([_]u8{}, false, "<root/>");
}

test "writes indented" {
    try expectWritten(.{ .a = .{ .b = 1 }, .c = .{ 1, 2 }, .e = Empty{} }, true, "<root>\n  <a>\n    <b>1</b>\n  </a>\n  <c>1</c>\n  <c>2</c>\n  <e/>\n</root>");
}

test "a written document reads back" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const text = try xml.write(a, .{ .name = "ana", .tags = .{ "x", "y" } }, "doc", true);
    const doc = (try xml.parse(a, text)).?;
    try std.testing.expectEqualStrings("ana", doc.get("name").?.string);
    try std.testing.expectEqualStrings("y", doc.get("tags").?.list[1].string);
}

test "printers refuse bad names and events out of order" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_][]const u8{ "", "1a", "a b", "a:b", "-a" }) |name| {
        var printer = xml.Printer.init(a, "root", false);
        try printer.startMap();
        try std.testing.expectError(error.InvalidName, printer.key(name));
    }
    var printer = xml.Printer.init(a, "root", false);
    try std.testing.expectError(error.OutOfOrder, printer.key("a"));
    try std.testing.expectError(error.OutOfOrder, printer.endMap());
    try std.testing.expectError(error.OutOfOrder, printer.endList());
    try printer.startMap();
    try std.testing.expectError(error.OutOfOrder, printer.scalar(.null));
    try printer.key("a");
    try std.testing.expectError(error.OutOfOrder, printer.key("b"));
    try std.testing.expectError(error.OutOfOrder, printer.endMap());
    try std.testing.expectError(error.OutOfOrder, printer.endList());
    try printer.startList();
    try std.testing.expectError(error.OutOfOrder, printer.key("b"));
    try std.testing.expectError(error.OutOfOrder, printer.endMap());
    try printer.endList();
    try printer.endMap();
    try std.testing.expectError(error.OutOfOrder, printer.scalar(.null));
}

test "running out of memory is reported" {
    try std.testing.expectError(error.OutOfMemory, xml.write(std.testing.failing_allocator, .{ .a = 1 }, "r", false));
    try std.testing.expectError(error.OutOfMemory, xml.parse(std.testing.failing_allocator, "<a x=\"1\"/>"));
}

test "elements go only so deep" {
    const depth = @import("serializer.zig").max_depth;
    const nested = @import("nested_text.zig").nested;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expect(try xml.parse(a, try nested(a, depth, "<a>", "1", "</a>")) != null);
    try std.testing.expectError(error.Syntax, xml.parse(a, try nested(a, depth + 1, "<a>", "1", "</a>")));
}
