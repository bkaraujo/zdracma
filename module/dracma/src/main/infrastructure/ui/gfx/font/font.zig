//! A TrueType font (outlines in `glyf`): its metrics, the glyph of each code point, kerning and outlines. Only reads
//! `data`, which must outlive the `Font`; a malformed font is `InvalidFont`, never a read outside it.
//!
//! The interface of `gfx/font/font/`, read as `gfx.font`.
const bytes = @import("infrastructure/ui/gfx/font/bytes.zig");
pub const Error = bytes.Error;
const types = @import("infrastructure/ui/gfx/font/font/types.zig");
pub const Box = types.Box;
pub const Font = types.Font;
pub const HMetrics = types.HMetrics;
