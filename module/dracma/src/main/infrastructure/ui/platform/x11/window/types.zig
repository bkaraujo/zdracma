//! The types of `platform/x11/window`. The functions are in `window.zig`; a type names the ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const commands = @import("infrastructure/ui/gfx.zig").commands;
const fonts = @import("infrastructure/ui/gfx.zig").font;
const glyph_cache = @import("infrastructure/ui/gfx.zig").glyphs;
const window = @import("infrastructure/ui/platform/x11/window/window.zig");

/// What drawing the X11 window keeps between frames: the fonts, the glyphs and the list last shown.
pub const Window = struct {
    gpa: Allocator,
    font_list: [2]fonts.Font,
    glyphs: glyph_cache.Glyphs,
    /// The list of the frame on the screen, to see what the next one changes.
    previous: std.ArrayList(commands.Command) = .empty,

    pub const init = window.init;
    pub const deinit = window.deinit;
    pub const content = window.content;
    pub const present = window.present;
};
