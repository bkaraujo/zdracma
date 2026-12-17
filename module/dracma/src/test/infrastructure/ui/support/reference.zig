//! Compares a drawn surface with its reference image in `src/test/infrastructure/ui/reference/<name>.pam`, by the hash of the pixels.
//! A new reference starts as an empty file. When they differ, with `DRACMA_REFERENCE_UPDATE=1` the surface becomes the
//! new reference; without it, it is written to `zig-out/reference/<name>.actual.pam` and the test fails.
//! The tests run from the root of the repository.
const std = @import("std");
const gpa = std.testing.allocator;
const io = std.testing.io;

const surfaces = @import("infrastructure/ui/gfx/cpu/surface.zig");
const pam = @import("pam.zig");

/// The visible pixels, row after row, without the excess of the stride.
pub fn visible(surface: surfaces.Surface) ![]u32 {
    const pixels = try gpa.alloc(u32, @as(usize, surface.width) * surface.height);
    for (0..surface.height) |y| {
        @memcpy(pixels[y * surface.width ..][0..surface.width], surface.pixels[y * surface.stride ..][0..surface.width]);
    }
    return pixels;
}

pub fn hash(pixels: []const u32) u64 {
    return std.hash.XxHash64.hash(0, std.mem.sliceAsBytes(pixels));
}

pub fn check(comptime name: []const u8, surface: surfaces.Surface) !void {
    const pixels = try visible(surface);
    defer gpa.free(pixels);
    if (try same(@embedFile("../reference/" ++ name ++ ".pam"), surface, pixels)) return;
    const update = try std.testing.environ.containsUnempty(gpa, "DRACMA_REFERENCE_UPDATE");
    const path = if (update) "module/dracma/src/test/infrastructure/ui/reference/" ++ name ++ ".pam" else "zig-out/reference/" ++ name ++ ".actual.pam";
    try save(path, surface, pixels);
    if (update) return;
    std.debug.print("{s}: differs from its reference; see {s}\n", .{ name, path });
    return error.ReferenceDiffers;
}

fn same(expected: []const u8, surface: surfaces.Surface, pixels: []const u32) !bool {
    if (expected.len == 0) return false;
    const image = try pam.read(gpa, expected);
    defer image.deinit(gpa);
    return image.width == surface.width and image.height == surface.height and hash(image.pixels) == hash(pixels);
}

fn save(path: []const u8, surface: surfaces.Surface, pixels: []const u32) !void {
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try pam.write(&out.writer, surface.width, surface.height, pixels);
    const cwd = std.Io.Dir.cwd();
    try cwd.createDirPath(io, std.fs.path.dirname(path) orelse ".");
    try cwd.writeFile(io, .{ .sub_path = path, .data = out.written() });
}
