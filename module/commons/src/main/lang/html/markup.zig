//! Writes a `Node` as HTML, escaping every text and attribute value.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Node = @import("lang/html/types.zig").Node;
const printing = @import("serializer/printing.zig");

/// The elements with no children and no closing tag.
const void_tags = [_][]const u8{
    "area",  "base",    "basefont", "br",   "col",   "embed",  "frame", "hr",  "img",
    "input", "isindex", "link",     "meta", "param", "source", "track", "wbr",
};

pub fn into(self: Node, out: *printing.Output) Allocator.Error!void {
    switch (self) {
        .text => |t| try escape(out, t),
        .raw => |r| try out.add(r),
        .fragment => |nodes| for (nodes) |node| try node.into(out),
        .element => |e| try intoElement(out, e),
    }
}

fn intoElement(out: *printing.Output, e: Node.Element) Allocator.Error!void {
    try out.print("<{s}", .{e.tag});
    for (e.attributes) |attribute| {
        try out.print(" {s}", .{attribute.name});
        const value = attribute.value orelse continue;
        try out.add("=\"");
        try escape(out, value);
        try out.add("\"");
    }
    try out.add(">");
    for (void_tags) |void_tag| if (std.mem.eql(u8, void_tag, e.tag)) return;
    for (e.children) |child| try child.into(out);
    try out.print("</{s}>", .{e.tag});
}

/// `& < > " '` as entities, the same for text and (double-quoted) attribute values.
fn escape(out: *printing.Output, text: []const u8) Allocator.Error!void {
    for (text) |c| switch (c) {
        '&' => try out.add("&amp;"),
        '<' => try out.add("&lt;"),
        '>' => try out.add("&gt;"),
        '"' => try out.add("&quot;"),
        '\'' => try out.add("&#39;"),
        else => try out.text.append(out.a, c),
    };
}
