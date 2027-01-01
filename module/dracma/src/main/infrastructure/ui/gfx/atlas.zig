//! The glyph atlas: one channel of coverage where glyph bitmaps are packed in shelves, and evicted one by one, the
//! least recently used first, when a new one does not fit. A glyph used in the current frame is never evicted: the
//! frame's list already draws it. Knows nothing of fonts.
//!
//! The interface of `gfx/atlas/`, for the rest of `gfx/`.
const atlas = @import("infrastructure/ui/gfx/atlas/atlas.zig");
pub const margin = atlas.margin;
pub const shelf_step = atlas.shelf_step;
const types = @import("infrastructure/ui/gfx/atlas/types.zig");
pub const Atlas = types.Atlas;
pub const Bitmap = types.Bitmap;
pub const Entry = types.Entry;
pub const Error = types.Error;
