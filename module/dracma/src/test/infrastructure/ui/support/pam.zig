//! PAM (`P7`, `RGB_ALPHA`, no compression): the reference images of the drawing tests. The bytes of each pixel are the
//! channels of the surface as they are, premultiplied: R, G, B, A.
const std = @import("std");

pub const Image = struct {
    width: u32,
    height: u32,
    pixels: []u32,

    pub fn deinit(self: Image, gpa: std.mem.Allocator) void {
        gpa.free(self.pixels);
    }
};

pub fn write(w: *std.Io.Writer, width: u32, height: u32, pixels: []const u32) !void {
    try w.print("P7\nWIDTH {d}\nHEIGHT {d}\nDEPTH 4\nMAXVAL 255\nTUPLTYPE RGB_ALPHA\nENDHDR\n", .{ width, height });
    for (pixels) |pixel| {
        try w.writeAll(&.{ @truncate(pixel >> 16), @truncate(pixel >> 8), @truncate(pixel), @truncate(pixel >> 24) });
    }
}

pub fn read(gpa: std.mem.Allocator, bytes: []const u8) !Image {
    const marker = "ENDHDR\n";
    const end = std.mem.indexOf(u8, bytes, marker) orelse return error.NotPam;
    var width: u32 = 0;
    var height: u32 = 0;
    var lines = std.mem.tokenizeScalar(u8, bytes[0..end], '\n');
    while (lines.next()) |line| {
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        const key = words.next() orelse continue;
        const value = words.next() orelse continue;
        if (std.mem.eql(u8, key, "WIDTH")) width = try std.fmt.parseInt(u32, value, 10);
        if (std.mem.eql(u8, key, "HEIGHT")) height = try std.fmt.parseInt(u32, value, 10);
    }
    const data = bytes[end + marker.len ..];
    if (data.len != @as(usize, width) * height * 4) return error.NotPam;
    const pixels = try gpa.alloc(u32, @as(usize, width) * height);
    for (pixels, 0..) |*pixel, index| {
        const p = data[index * 4 ..][0..4];
        pixel.* = @as(u32, p[3]) << 24 | @as(u32, p[0]) << 16 | @as(u32, p[1]) << 8 | p[2];
    }
    return .{ .width = width, .height = height, .pixels = pixels };
}
