//! The glyph cache: the coverage of a glyph key, from the atlas or rasterized and put in it. It is the glyph source of
//! the backend, which asks with no allocator, so it keeps its own.
const std = @import("std");
const Allocator = std.mem.Allocator;

const logger = @import("commons/logger.zig");
const atlases = @import("infrastructure/ui/gfx/atlas.zig");
const commands = @import("infrastructure/ui/gfx/commands.zig");
const GlyphKey = commands.GlyphKey;
const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const hinters = @import("infrastructure/ui/gfx/font/hint/hinter.zig");
const outlines = @import("infrastructure/ui/gfx/font/outline.zig");
const sources = @import("infrastructure/ui/gfx/sources.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.ui.gfx";
/// The cache of one window; it owns the atlas and the hinters, not the fonts.
pub const Glyphs = struct {
    gpa: Allocator,
    /// By `FontId`.
    fonts: []const fonts.Font,
    /// By `FontId`: null for a font with no hints to run.
    hinters: []?hinters.Hinter,
    atlas: atlases.Atlas,
    rasterizer: outlines.Rasterizer = .{},
    outline: outlines.Outline = .{},
    /// Glyphs rasterized so far.
    rasterized: u32 = 0,

    /// `list` must outlive it.
    pub fn init(gpa: Allocator, list: []const fonts.Font, width: u16, height: u16) Allocator.Error!Glyphs {
        logger.trace(module_name, "glyphs initializing ({d} fonts, atlas {d}x{d})", .{ list.len, width, height });
        const hinting = try gpa.alloc(?hinters.Hinter, list.len);
        @memset(hinting, null);
        var self: Glyphs = .{ .gpa = gpa, .fonts = list, .hinters = hinting, .atlas = .{ .pixels = &.{}, .width = 0, .height = 0 } };
        errdefer self.deinit();
        for (hinting, list) |*hinter, *font| hinter.* = try .init(gpa, font);
        self.atlas = try .init(gpa, width, height);
        return self;
    }

    pub fn deinit(self: *Glyphs) void {
        logger.trace(module_name, "glyphs closing", .{});
        for (self.hinters) |*hinter| {
            if (hinter.*) |*h| h.deinit(self.gpa);
        }
        self.gpa.free(self.hinters);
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

    /// At `size · scale / 120` pixels (26.6): hinted when the font can be, the outline then in pixels. The font of the
    /// icons has their outlines, not hinted.
    fn rasterize(self: *Glyphs, key: GlyphKey) !outlines.Bitmap {
        const size: i32 = @intCast(@as(u32, key.size) * key.scale / 120);
        if (size <= 0 or size > outlines.max_pixel_size * 64) return error.InvalidSize;

        const icons = @import("infrastructure/ui/gfx/icons.zig");
        if (key.font == icons.font) {
            try icons.outline(self.gpa, key.glyph, &self.outline);
            self.rasterized += 1;
            return self.rasterizer.rasterize(self.gpa, &self.outline, .{ .units_per_em = icons.units_per_em, .pixel_size = size });
        }
        const index = @intFromEnum(key.font);
        if (index >= self.fonts.len) return error.InvalidFont;
        const font = &self.fonts[index];
        var spec: outlines.Spec = .{ .units_per_em = font.units_per_em, .pixel_size = size, .subpixel = key.subpixel };
        const hinted = if (self.hinters[index]) |*hinter| try hinter.outline(self.gpa, key.glyph, size, &self.outline) else false;
        if (hinted) {
            spec.units_per_em = 1;
            spec.pixel_size = 64;
        } else try font.outline(self.gpa, key.glyph, &self.outline);
        self.rasterized += 1;
        return self.rasterizer.rasterize(self.gpa, &self.outline, spec);
    }
};
