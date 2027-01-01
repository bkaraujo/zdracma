//! The types of `gfx/atlas`. The functions are in `atlas.zig`; a type names the ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const atlas = @import("infrastructure/ui/gfx/atlas/atlas.zig");
const commands = @import("infrastructure/ui/gfx/commands.zig");
const GlyphKey = commands.GlyphKey;

/// Where a glyph is in the atlas, and where it goes from the pen.
pub const Entry = struct { x: u16, y: u16, width: u16, height: u16, left: i16, top: i16 };

/// Coverage of a glyph to put in, row after row.
pub const Bitmap = struct { pixels: []const u8, width: u16, height: u16, left: i16, top: i16 };

/// `AtlasFull`: what is in the way is all used in this frame; `GlyphTooLarge`: it would not fit even in an empty atlas.
pub const Error = error{ AtlasFull, GlyphTooLarge } || Allocator.Error;

/// Free pixels of a shelf, from `x`.
pub const Span = struct { x: u16, width: u16 };

/// A row of glyphs of about the same height; `free` holds its free spans, by `x`, apart.
pub const Shelf = struct { y: u16, height: u16, free: std.ArrayList(Span) };

/// A glyph in the atlas: the frame it was last used in, and the `clock` of that use.
pub const Slot = struct { entry: Entry, frame: u32, used: u64 };

/// Owns its pixels, `width` × `height`, one byte of coverage each.
pub const Atlas = struct {
    pixels: []u8,
    width: u16,
    height: u16,
    /// By `y`.
    shelves: std.ArrayList(Shelf) = .empty,
    entries: std.AutoHashMapUnmanaged(GlyphKey, Slot) = .empty,
    frame: u32 = 0,
    /// Grows at each use; the slot with the smallest `used` is the least recently used.
    clock: u64 = 0,

    pub const init = atlas.init;
    pub const deinit = atlas.deinit;
    pub const beginFrame = atlas.beginFrame;
    pub const get = atlas.get;
    pub const put = atlas.put;
    pub const coverage = atlas.coverage;
};
