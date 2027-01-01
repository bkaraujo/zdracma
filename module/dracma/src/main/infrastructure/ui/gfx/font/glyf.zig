//! The `loca` and `glyf` tables: where each glyph is and its contours, simple or made of other glyphs.
//!
//! The interface of `gfx/font/glyf/`, for the rest of `gfx/`.
const components_of = @import("infrastructure/ui/gfx/font/glyf/components.zig");
pub const with_instructions = components_of.with_instructions;
const glyfs = @import("infrastructure/ui/gfx/font/glyf/glyf.zig");
pub const instructions = glyfs.instructions;
pub const load = glyfs.load;
pub const max_depth = glyfs.max_depth;
pub const max_points = glyfs.max_points;
pub const one_scale = glyfs.one_scale;
pub const round_xy = glyfs.round_xy;
pub const scaled_offset = glyfs.scaled_offset;
pub const simple = glyfs.simple;
pub const two_scales = glyfs.two_scales;
pub const words = glyfs.words;
pub const xy_values = glyfs.xy_values;
const types = @import("infrastructure/ui/gfx/font/glyf/types.zig");
pub const Component = types.Component;
pub const Components = types.Components;
pub const Error = types.Error;
pub const Tables = types.Tables;
pub const matrix = types.matrix;
pub const more = types.more;
