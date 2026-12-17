//! A glyph source with no atlas: it rasterizes each glyph when asked, from one font. Enough to draw text in the tests
//! of the font before the cache exists; any error gives no glyph.
const std = @import("std");
const gpa = std.testing.allocator;

const commands = @import("infrastructure/ui/gfx/commands.zig");
const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const outlines = @import("infrastructure/ui/gfx/font/outline.zig");
const sources = @import("infrastructure/ui/gfx/sources.zig");

pub const Glyphs = struct {
    font: *const fonts.Font,
    outline: outlines.Outline = .{},
    rasterizer: outlines.Rasterizer = .{},

    pub fn deinit(self: *Glyphs) void {
        self.outline.deinit(gpa);
        self.rasterizer.deinit(gpa);
    }

    pub fn source(self: *Glyphs) sources.GlyphSource {
        return .{ .context = self, .coverageFn = coverageOf };
    }

    /// The coverage of `key`, valid until the next call.
    pub fn coverage(self: *Glyphs, key: commands.GlyphKey) ?sources.Coverage {
        self.font.outline(gpa, key.glyph, &self.outline) catch return null;
        const spec: outlines.Spec = .{ .units_per_em = self.font.units_per_em, .pixel_size = key.size, .subpixel = key.subpixel };
        const bitmap = self.rasterizer.rasterize(gpa, &self.outline, spec) catch return null;
        return .{
            .pixels = bitmap.pixels,
            .width = bitmap.width,
            .height = bitmap.height,
            .stride = bitmap.width,
            .left = bitmap.left,
            .top = bitmap.top,
        };
    }

    fn coverageOf(context: *anyopaque, key: commands.GlyphKey) ?sources.Coverage {
        const self: *Glyphs = @ptrCast(@alignCast(context));
        return self.coverage(key);
    }
};

/// Where a line of text goes: from `at` (pixels, on the baseline), at `size` (1/64 px).
pub const Line = struct { font: *const fonts.Font, glyphs: sources.GlyphSource, at: [2]i32, size: u16 };

/// Lays `text` out on one line by advance and kerning, each origin rounded to the pixel, and appends its glyphs to
/// `list`, with bounds from the glyph source.
pub fn line(scratch: std.mem.Allocator, list: *commands.List, text: []const u8, where: Line) !void {
    const font = where.font;
    const at = where.at;
    const size = where.size;
    var pen: i64 = @as(i64, at[0]) * 64;
    var previous: ?u16 = null;
    var code_points = (try std.unicode.Utf8View.init(text)).iterator();
    while (code_points.nextCodepoint()) |code_point| {
        const glyph = font.glyphIndex(code_point);
        if (previous) |left| pen += scaled(font, font.kerning(left, glyph), size);
        const key: commands.GlyphKey = .{ .font = @enumFromInt(0), .glyph = glyph, .size = size, .scale = 120, .subpixel = 0 };
        const origin: [2]i32 = .{ @intCast(@divFloor(pen + 32, 64)), at[1] };
        if (where.glyphs.coverage(key)) |found| {
            const bounds: commands.Rect = .{ .x = origin[0] + found.left, .y = origin[1] + found.top, .w = found.width, .h = found.height };
            try list.glyph(scratch, .{ .key = key, .origin = origin, .bounds = bounds, .color = .{ .r = 0, .g = 0, .b = 0, .a = 255 } });
        }
        pen += scaled(font, @intCast((try font.metrics(glyph)).advance), size);
        previous = glyph;
    }
}

/// `units` of the font at `size` (1/64 px), in 1/64 px.
fn scaled(font: *const fonts.Font, units: i32, size: u16) i64 {
    return @divFloor(@as(i64, units) * size, font.units_per_em);
}
