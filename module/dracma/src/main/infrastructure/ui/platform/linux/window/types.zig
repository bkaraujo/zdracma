//! The types of `platform/linux/window`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const commands = @import("infrastructure/ui/gfx.zig").commands;
const fonts = @import("infrastructure/ui/gfx.zig").font;
const glyph_cache = @import("infrastructure/ui/gfx.zig").glyphs;
const window = @import("infrastructure/ui/platform/linux/window/window.zig");

/// What drawing the Wayland window keeps between frames: the fonts, the glyphs and the list last shown.
pub const Window = struct {
    gpa: Allocator,
    font_list: [2]fonts.Font,
    glyphs: glyph_cache.Glyphs,
    /// The list of the frame on the screen, to see what the next one changes.
    previous: std.ArrayList(commands.Command) = .empty,

    pub const init = window.init;
    pub const deinit = window.deinit;
    pub const present = window.present;
};
