//! The images the app shows, in the binary: the logo, the coin of the dracma (its `static/coin.png`, reduced to 64 by
//! 64, straight RGBA in `logo.rgba`). The image source of the backend.
const std = @import("std");

const commands = @import("infrastructure/ui/gfx/commands.zig");
const sources = @import("infrastructure/ui/gfx/sources.zig");

pub const logo: commands.ImageId = @fromBackingInt(@intCast(1));

/// The side of the logo, in pixels.
pub const side = 64;

const logo_pixels: [side * side]u32 = pixels: {
    @setEvalBranchQuota(100_000);
    var into: [side * side]u32 = undefined;
    premultiply(@embedFile("logo.rgba"), &into);
    break :pixels into;
};

/// Straight RGBA bytes into premultiplied `0xAARRGGBB`, a pixel each four bytes.
pub fn premultiply(rgba: []const u8, into: []u32) void {
    for (into, 0..) |*pixel, index| {
        const at = rgba[index * 4 ..][0..4];
        const alpha: u32 = at[3];
        pixel.* = alpha << 24 | times(at[0], alpha) << 16 | times(at[1], alpha) << 8 | times(at[2], alpha);
    }
}

/// `channel · alpha / 255`, rounded.
fn times(channel: u8, alpha: u32) u32 {
    return (@as(u32, channel) * alpha + 127) / 255;
}

/// The pixels of `id`; null for an image the app does not have.
pub fn pixels(id: commands.ImageId) ?sources.ImagePixels {
    if (id != logo) return null;
    return .{ .pixels = &logo_pixels, .width = side, .height = side, .stride = side };
}

fn pixelsOf(_: *anyopaque, id: commands.ImageId) ?sources.ImagePixels {
    return pixels(id);
}

var nothing: u8 = 0;

pub fn source() sources.ImageSource {
    return .{ .context = &nothing, .pixelsFn = pixelsOf };
}
