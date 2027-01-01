//! Text in lines: broken after spaces and at line breaks, cut with an ellipsis, aligned, and placed glyph by glyph
//! at a quarter of a pixel. One font, no shaping: precomposed accents draw as they are, combining marks as glyphs of
//! their own. The pen sums are the ones of `measure`.
//!
//! The interface of `gfx/text/layout/`, read as `gfx.layout`.
const layout_of = @import("infrastructure/ui/gfx/text/layout/layout.zig");
pub const emit = layout_of.emit;
pub const layout = layout_of.layout;
const types = @import("infrastructure/ui/gfx/text/layout/types.zig");
pub const Align = types.Align;
pub const Laid = types.Laid;
pub const Options = types.Options;
pub const Placed = types.Placed;
const measures = @import("infrastructure/ui/gfx/text/measure.zig");
pub const Style = measures.Style;
