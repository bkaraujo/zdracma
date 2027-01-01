//! The glyph cache: the coverage of a glyph key, from the atlas or rasterized and put in it. It is the glyph source of
//! the backend, which asks with no allocator, so it keeps its own.
//!
//! The interface of `gfx/glyphs/`, read as `gfx.glyphs`.
const types = @import("infrastructure/ui/gfx/glyphs/types.zig");
pub const Glyphs = types.Glyphs;
