//! Small PDFs made for the tests: the objects in the order of their numbers, with a classic cross reference.
const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Options = struct {
    /// More of the trailer, such as `/Encrypt 5 0 R`.
    trailer: []const u8 = "",
};

/// `bodies[0]` is the object 1, which is the catalogue.
pub fn build(a: Allocator, bodies: []const []const u8, options: Options) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "%PDF-1.7\n");
    const offsets = try a.alloc(usize, bodies.len);
    for (bodies, offsets, 1..) |body, *offset, number| {
        offset.* = out.items.len;
        try out.print(a, "{d} 0 obj\n{s}\nendobj\n", .{ number, body });
    }
    const table = out.items.len;
    try out.print(a, "xref\n0 {d}\n0000000000 65535 f \n", .{bodies.len + 1});
    for (offsets) |offset| try out.print(a, "{d:0>10} 00000 n \n", .{offset});
    try out.print(a, "trailer\n<< /Root 1 0 R {s} >>\nstartxref\n{d}\n%%EOF\n", .{ options.trailer, table });
    return out.items;
}

/// A stream of that dictionary (without `<<` and `>>`) and that content.
pub fn stream(a: Allocator, dict: []const u8, content: []const u8) ![]const u8 {
    return std.fmt.allocPrint(a, "<< {s} /Length {d} >>\nstream\n{s}\nendstream", .{ dict, content.len, content });
}

pub const font = "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>";

/// A document of one page with that content, its font `/F1`; `more` are the objects from 6 on.
pub fn page(a: Allocator, content: []const u8, resources: []const u8, more: []const []const u8) ![]const u8 {
    var bodies: std.ArrayList([]const u8) = .empty;
    try bodies.appendSlice(a, &.{
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Kids [3 0 R] /Count 1 /MediaBox [0 0 600 800] >>",
        try std.fmt.allocPrint(a, "<< /Type /Page /Parent 2 0 R /Resources << /Font << /F1 4 0 R >> {s} >> /Contents 5 0 R >>", .{resources}),
        font,
        try stream(a, "", content),
    });
    try bodies.appendSlice(a, more);
    return build(a, bodies.items, .{});
}
