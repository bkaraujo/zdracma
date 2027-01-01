//! The drawing primitives the UI emits and a backend draws: a list of commands in physical pixels, origin at the top
//! left and y down. Whole pixels are `i32`; where there is subpixel (line ends and widths) the unit is 26.6 fixed
//! point (`Fixed`, 64 = 1 px). Colors are 8-bit RGBA, not premultiplied: the backend premultiplies when it draws.
//! The screen scale is in 1/120 (120 = 1.0).
//!
//! The interface of `gfx/commands/`, read as `gfx.commands`.
const commands_of = @import("infrastructure/ui/gfx/commands/commands.zig");
pub const bounds = commands_of.bounds;
pub const ceil = commands_of.ceil;
pub const floor = commands_of.floor;
pub const fromPixels = commands_of.fromPixels;
pub const lineBounds = commands_of.lineBounds;
pub const one = commands_of.one;
const list = @import("infrastructure/ui/gfx/commands/list.zig");
pub const max_depth = list.max_depth;
const types = @import("infrastructure/ui/gfx/commands/types.zig");
pub const Border = types.Border;
pub const Color = types.Color;
pub const Command = types.Command;
pub const Error = types.Error;
pub const Fill = types.Fill;
pub const Fixed = types.Fixed;
pub const FontId = types.FontId;
pub const Glyph = types.Glyph;
pub const GlyphKey = types.GlyphKey;
pub const Image = types.Image;
pub const ImageId = types.ImageId;
pub const Line = types.Line;
pub const List = types.List;
pub const Point = types.Point;
pub const Rect = types.Rect;
