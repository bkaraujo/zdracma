const std = @import("std");

const html = @import("lang/html.zig");
const Builder = html.Builder;

fn expectPage(build: anytype, expected: []const u8) !void {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var b = Builder.init(arena.allocator());
    try std.testing.expectEqualStrings(expected, try b.render(build(&b)));
}

fn simple(b: *Builder) html.Node {
    return b.div(.{ html.cls("box"), html.id("x"), b.p(.{ b.text("a < b & \"c\" 'd'") }), html.disabled });
}

fn voids(b: *Builder) html.Node {
    return b.p(.{ b.br(.{}), b.input(.{ html.kind("text"), html.named("q"), html.valued("v\"") }), b.img(.{ html.src("a.png"), b.text("dropped") }) });
}

fn composed(b: *Builder) html.Node {
    const items = [_][]const u8{ "one", "<two>" };
    return b.ul(.{ b.each(&items, row), b.when(true, b.li(.{b.text("yes")})), b.when(false, b.li(.{b.text("no")})), b.fragment(.{ b.hr(.{}), b.raw("<!-- x -->") }) });
}

fn row(b: *Builder, item: []const u8) html.Node {
    return b.li(.{b.text(item)});
}

fn slices(b: *Builder) html.Node {
    const nodes = [_]html.Node{ b.text("a"), b.text("b") };
    const list: []const html.Node = &nodes;
    return b.span(.{list});
}

test "renders and escapes" {
    try expectPage(simple, "<div class=\"box\" id=\"x\" disabled><p>a &lt; b &amp; &quot;c&quot; &#39;d&#39;</p></div>");
}

test "void elements have no children and no closing tag" {
    try expectPage(voids, "<p><br><input type=\"text\" name=\"q\" value=\"v&quot;\"><img src=\"a.png\"></p>");
}

test "each, when, fragment and raw" {
    try expectPage(composed, "<ul><li>one</li><li>&lt;two&gt;</li><li>yes</li><hr><!-- x --></ul>");
}

test "lists of nodes are content" {
    try expectPage(slices, "<span>ab</span>");
}

test "every attribute helper writes its name" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var b = Builder.init(arena.allocator());
    const node = b.a(.{
        html.href("/x"), html.htmlFor("f"), html.tooltip("t"), html.lang("pt"), html.action("/a"), html.method("post"), html.rel("r"),
        html.placeholder("p"), html.data("k", "v"), html.required, html.checked, html.selected, html.readonly, html.hidden,
        html.attr("aria-label", "l"), html.flag("open"), b.dynamicAttr("x-on:click", "go"), b.dynamicAttr("q", null),
    });
    try std.testing.expectEqualStrings(
        "<a href=\"/x\" for=\"f\" title=\"t\" lang=\"pt\" action=\"/a\" method=\"post\" rel=\"r\" placeholder=\"p\" data-k=\"v\" required checked " ++
            "selected readonly hidden aria-label=\"l\" open x-on:click=\"go\" q></a>",
        try b.render(node),
    );
}

test "every tag function builds its element" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var b = Builder.init(arena.allocator());
    try std.testing.expectEqualStrings("<var></var>", try b.render(b.@"var"(.{})));
    try std.testing.expectEqualStrings("<h6></h6>", try b.render(b.h6(.{})));
    try std.testing.expectEqualStrings("<my-widget></my-widget>", try b.render(b.element("my-widget", .{})));
}

test "documents have a doctype and a charset" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var b = Builder.init(arena.allocator());
    const five = try b.document(.html5, b.html(.{ html.lang("pt-BR"), b.head(.{html.Dialect.html5.metaCharset(&b, "UTF-8")}), b.body(.{}) }));
    try std.testing.expectEqualStrings("<!DOCTYPE html><html lang=\"pt-BR\"><head><meta charset=\"UTF-8\"></head><body></body></html>", five);
    const four = try b.document(.html4, b.html(.{b.head(.{html.Dialect.html4.metaCharset(&b, "UTF-8")})}));
    try std.testing.expectEqualStrings(
        "<!DOCTYPE HTML PUBLIC \"-//W3C//DTD HTML 4.01//EN\" \"http://www.w3.org/TR/html4/strict.dtd\">" ++
            "<html><head><meta http-equiv=\"Content-Type\" content=\"text/html; charset=UTF-8\"></head></html>",
        four,
    );
}

test "inline script and style are not escaped, but cannot close themselves" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var b = Builder.init(arena.allocator());
    try std.testing.expectEqualStrings("<script>if (a < b) go();</script>", try b.render(b.scriptText("if (a < b) go();")));
    try std.testing.expectEqualStrings("<style>a > b {}</style>", try b.render(b.styleText("a > b {}")));
    _ = b.scriptText("x</SCRIPT><b>");
    _ = b.styleText("</style>");
    try std.testing.expectError(error.InvalidName, b.render(b.text("ok")));
}

test "names that could inject markup are refused" {
    for ([_][]const u8{ "", "1a", "a b", "a>", "a/b", "a_b" }) |tag| {
        var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
        defer arena.deinit();
        var b = Builder.init(arena.allocator());
        _ = b.element(tag, .{});
        try std.testing.expectError(error.InvalidName, b.render(b.text("x")));
    }
    for ([_][]const u8{ "", "1a", "a b", "a=b", "a\"", "a/", "<a" }) |attribute| {
        var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
        defer arena.deinit();
        var b = Builder.init(arena.allocator());
        _ = b.dynamicAttr(attribute, null);
        try std.testing.expectError(error.InvalidName, b.render(b.text("x")));
    }
    try std.testing.expect(html.isAttribute("@click"));
    try std.testing.expect(html.isAttribute("hx-on::after-request"));
    try std.testing.expect(html.isTag("x-y1"));
}

test "running out of memory is reported" {
    var b = Builder.init(std.testing.failing_allocator);
    _ = b.div(.{b.text("x")});
    try std.testing.expectError(error.OutOfMemory, b.render(b.text("x")));
    var c = Builder.init(std.testing.failing_allocator);
    const items = [_]u8{1};
    _ = c.each(&items, struct {
        fn make(builder: *Builder, item: u8) html.Node {
            return builder.text(&.{item});
        }
    }.make);
    try std.testing.expectError(error.OutOfMemory, c.render(c.text("x")));
    var d = Builder.init(std.testing.failing_allocator);
    _ = d.concat("a", "b");
    try std.testing.expectError(error.OutOfMemory, d.render(d.text("x")));
    const e = Builder.init(std.testing.allocator);
    var out: @import("serializer/printing.zig").Output = .{ .a = std.testing.failing_allocator };
    try std.testing.expectError(error.OutOfMemory, (html.Node{ .text = "x" }).into(&out));
    _ = &e;
}
