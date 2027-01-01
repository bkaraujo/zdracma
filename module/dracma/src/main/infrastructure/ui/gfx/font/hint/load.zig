//! Loads a glyph hinted, as FreeType does: a simple glyph scaled to 26.6 with its four phantom points, then its
//! instructions; a composite glyph from its components, each hinted, transformed and moved, then its own
//! instructions on all their points.
//!
//! The interface of `gfx/font/hint/load/`, for the rest of `gfx/`.
const load_of = @import("infrastructure/ui/gfx/font/hint/load/load.zig");
pub const glyph = load_of.glyph;
const types = @import("infrastructure/ui/gfx/font/hint/load/types.zig");
pub const Error = types.Error;
pub const Work = types.Work;
