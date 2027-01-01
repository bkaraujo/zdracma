//! The types of `gfx/font/hint/hinter`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const hinter = @import("infrastructure/ui/gfx/font/hint/hinter/hinter.zig");
const machine = @import("infrastructure/ui/gfx/font/hint/interpreter.zig");
const load = @import("infrastructure/ui/gfx/font/hint/load.zig");
const state = @import("infrastructure/ui/gfx/font/hint/state.zig");
const tables = @import("infrastructure/ui/gfx/font/hint/tables.zig");

/// One for each font; it keeps what `prep` left at the last size, so another glyph of that size does not run it again.
pub const Hinter = struct {
    font: *const fonts.Font,
    tables: tables.Tables,
    /// The stack, the storage and the control values, in one block.
    values: []i32 = &.{},
    stack: []i32 = &.{},
    /// After `prep`, then the copy one glyph changes.
    storage: [2][]i32 = .{ &.{}, &.{} },
    cvt: [2][]i32 = .{ &.{}, &.{} },
    functions: machine.Functions = .{ .defs = &.{} },
    twilight: [2]state.Points = .{ .{}, .{} },
    /// The graphics state `prep` leaves to the glyphs.
    gs: state.GraphicsState = .{},
    /// The size `prep` last ran at (26.6; 0 for none), and whether it ran to its end.
    size: i32 = 0,
    ready: bool = false,
    work: load.Work = .{},

    pub const init = hinter.init;
    pub const deinit = hinter.deinit;
    pub const exec = hinter.exec;
    pub const scale = hinter.scale;
    pub const outline = hinter.outline;
};
