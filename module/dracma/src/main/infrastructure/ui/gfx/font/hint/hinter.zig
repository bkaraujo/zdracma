//! The hinter of a font: its functions, its memory, and the size its control value program last ran at. It hints a
//! glyph by running its instructions as FreeType's interpreter version 40 does in backward compatibility: points
//! move only in y, so advances and x stay as scaled.
//!
//! The interface of `gfx/font/hint/hinter/`, for the rest of `gfx/`.
const types = @import("infrastructure/ui/gfx/font/hint/hinter/types.zig");
pub const Hinter = types.Hinter;
