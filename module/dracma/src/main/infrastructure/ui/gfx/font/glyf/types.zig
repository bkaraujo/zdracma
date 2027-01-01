//! The types of `gfx/font/glyf`. The functions are in the other files of the directory; a type names the ones that are
//! its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const bytes = @import("infrastructure/ui/gfx/font/bytes.zig");
const components_of = @import("infrastructure/ui/gfx/font/glyf/components.zig");
const tables_of = @import("infrastructure/ui/gfx/font/glyf/tables.zig");

/// What reading an outline fails with.
pub const Error = bytes.Error || Allocator.Error;

/// The two tables, inside the font's bytes: `long` tells offsets of 32 bits in `loca`, `count` is how many glyphs.
pub const Tables = struct {
    glyf: []const u8,
    loca: []const u8,
    long: bool,
    count: u16,

    pub const init = tables_of.init;
    pub const data = tables_of.data;
};

/// Which coordinate `coordinates` reads; the names are the fields of `Point`.
pub const Axis = enum { x, y };

/// Flag of a component: another one follows it.
pub const more = 0x20;
/// Flag of a component: the four values of its matrix follow.
pub const matrix = 0x80;

/// A component of a composite glyph: another glyph, its flags, its offset (or, without `xy_values`, the points to
/// match) and its matrix `a b c d` in 2.14 (x' = a·x + c·y, y' = b·x + d·y).
pub const Component = struct { glyph: u16, flags: u16, arguments: [2]i16, matrix: [4]i16 };

/// The components of a composite glyph, then its instructions.
pub const Components = struct {
    data: []const u8,
    at: u64 = 10,
    flags: u16 = more,

    pub const next = components_of.next;
    pub const instructions = components_of.instructions;
};
