//! The glyph cache: the coverage of a glyph key, from the atlas or rasterized and put in it. It is the glyph source of
//! the backend, which asks with no allocator, so it keeps its own.
const std = @import("std");
const commands = @import("gfx/commands.zig");
const sources = @import("gfx/sources.zig");
const atlases = @import("gfx/atlas.zig");
const fonts = @import("gfx/font/font.zig");
const outlines = @import("gfx/font/outline.zig");
const Allocator = std.mem.Allocator;
const GlyphKey = commands.GlyphKey;

pub const Glyphs = struct {
    gpa: Allocator,
    /// By `FontId`.
    fonts: []const fonts.Font,
    atlas: atlases.Atlas,
    rasterizer: outlines.Rasterizer = .{},
    outline: outlines.Outline = .{},
    /// Glyphs rasterized so far.
    rasterized: u32 = 0,

    pub fn init(gpa: Allocator, list: []const fonts.Font, width: u16, height: u16) Allocator.Error!Glyphs {
        return .{ .gpa = gpa, .fonts = list, .atlas = try .init(gpa, width, height) };
    }

    pub fn deinit(self: *Glyphs) void {
        self.atlas.deinit(self.gpa);
        self.rasterizer.deinit(self.gpa);
        self.outline.deinit(self.gpa);
    }

    /// Once a frame, before its list is drawn.
    pub fn beginFrame(self: *Glyphs) void {
        self.atlas.beginFrame();
    }

    pub fn source(self: *Glyphs) sources.GlyphSource {
        return .{ .context = self, .coverageFn = coverageOf };
    }

    /// From the atlas; or rasterized and put in it; or, when it does not fit, the rasterizer's own bitmap, valid until
    /// the next call. Null for a font that is not there, a glyph it cannot read, or no memory.
    pub fn coverage(self: *Glyphs, key: GlyphKey) ?sources.Coverage {
        if (self.atlas.get(key)) |entry| return self.atlas.coverage(entry);
        const b = self.rasterize(key) catch return null;
        const bitmap: atlases.Bitmap = .{ .pixels = b.pixels, .width = b.width, .height = b.height, .left = b.left, .top = b.top };
        const entry = self.atlas.put(self.gpa, key, bitmap) catch |err| {
            if (err == error.OutOfMemory) return null;
            return .{ .pixels = b.pixels, .width = b.width, .height = b.height, .stride = b.width, .left = b.left, .top = b.top };
        };
        return self.atlas.coverage(entry);
    }

    fn coverageOf(context: *anyopaque, key: GlyphKey) ?sources.Coverage {
        const self: *Glyphs = @ptrCast(@alignCast(context));
        return self.coverage(key);
    }

    /// At `size · scale / 120` pixels (26.6).
    fn rasterize(self: *Glyphs, key: GlyphKey) !outlines.Bitmap {
        const index = @intFromEnum(key.font);
        if (index >= self.fonts.len) return error.InvalidFont;
        const font = &self.fonts[index];
        try font.outline(self.gpa, key.glyph, &self.outline);
        self.rasterized += 1;
        const size = @as(u32, key.size) * key.scale / 120;
        const spec: outlines.Spec = .{ .units_per_em = font.units_per_em, .pixel_size = @intCast(size), .subpixel = key.subpixel };
        return self.rasterizer.rasterize(self.gpa, &self.outline, spec);
    }
};
