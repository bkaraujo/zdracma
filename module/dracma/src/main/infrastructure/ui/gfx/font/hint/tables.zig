//! What the font gives the interpreter: its programs, its control values, the sizes of its memory (`maxp` 1.0) and the
//! vertical metrics of the phantom points.
const bytes = @import("infrastructure/ui/gfx/font/bytes.zig");

/// The slices are inside the font's bytes. `twilight` (points), `storage`, `functions` and `stack` (values) are the
/// most its programs use, as `maxp` says.
pub const Tables = struct {
    /// The font program, run once.
    fpgm: []const u8 = &.{},
    /// The control value program, run at each size.
    prep: []const u8 = &.{},
    /// The control values, 16-bit font units.
    cvt: []const u8 = &.{},
    twilight: u16 = 0,
    storage: u16 = 0,
    functions: u16 = 0,
    stack: u16 = 0,
    /// The top of every glyph and its vertical advance, from `OS/2` (else `hhea`), as FreeType places the phantom
    /// points without `vmtx`.
    ascender: i16 = 0,
    vertical_advance: u16 = 0,
};

/// The tables the interpreter reads; `os2`, `fpgm`, `prep` and `cvt` may be missing.
pub const Sources = struct {
    maxp: []const u8,
    hhea: []const u8,
    os2: ?[]const u8 = null,
    fpgm: ?[]const u8 = null,
    prep: ?[]const u8 = null,
    cvt: ?[]const u8 = null,
};

/// Null for `maxp` 0.5, which has no sizes for the interpreter.
pub fn parse(sources: Sources) bytes.Error!?Tables {
    if (try bytes.int(u32, sources.maxp, 0) != 0x00010000) return null;
    const maxp = try bytes.slice(sources.maxp, 0, 32);
    const vertical: [2]i16 = if (sources.os2) |os2|
        .{ try bytes.int(i16, os2, 68), try bytes.int(i16, os2, 70) }
    else
        .{ try bytes.int(i16, sources.hhea, 4), try bytes.int(i16, sources.hhea, 6) };
    return .{
        .fpgm = sources.fpgm orelse &.{},
        .prep = sources.prep orelse &.{},
        .cvt = sources.cvt orelse &.{},
        .twilight = try bytes.int(u16, maxp, 16),
        .storage = try bytes.int(u16, maxp, 18),
        .functions = try bytes.int(u16, maxp, 20),
        .stack = try bytes.int(u16, maxp, 24),
        .ascender = vertical[0],
        .vertical_advance = @intCast(@abs(@as(i32, vertical[0]) - vertical[1])),
    };
}
