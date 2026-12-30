//! The types of `pdf/content`: what a content stream sets and shows. The functions are in the other files of the directory;
//! a type names the ones that are its methods.
const std = @import("std");

const interpreters = @import("pdf/content/interpreter.zig");
const matrices = @import("pdf/content/matrix.zig");
const states = @import("pdf/content/state.zig");
const File = @import("pdf/document/types.zig").File;
const Font = @import("pdf/font/types.zig").Font;
const Dict = @import("pdf/object/types.zig").Dict;

/// The operators read, by the names they have in the stream; any other is passed over.
pub const Operator = enum { q, Q, cm, BT, Tf, Td, TD, Tm, @"T*", TL, Tc, Tw, Tz, Ts, Tj, TJ, @"'", @"\"", Do };

/// A transformation of the plane of a page, `[a b c d e f]`; the identity by default.
pub const Matrix = struct {
    values: [6]f64 = .{ 1, 0, 0, 1, 0, 0 },

    pub const translation = matrices.translation;
    pub const of = matrices.of;
    pub const times = matrices.times;
};

/// Where it starts and ends on the page, with `y` growing upwards, and the width of a space there.
pub const Glyph = struct { x: f64, y: f64, end: f64, space: f64, height: f64, text: []const u8 };

/// What the operators set. `ctm` takes to the page; `text` is where the next glyph goes and `line` where its line
/// starts; `scale` is the horizontal one, 1 for 100%.
pub const State = struct {
    ctm: Matrix = .{},
    text: Matrix = .{},
    line: Matrix = .{},
    font: ?*const Font = null,
    size: f64 = 0,
    leading: f64 = 0,
    char_spacing: f64 = 0,
    word_spacing: f64 = 0,
    scale: f64 = 1,
    rise: f64 = 0,

    pub const begin = states.begin;
    pub const newLine = states.newLine;
    pub const advance = states.advance;
    pub const set = states.set;
};

/// Runs one content stream, adding its glyphs to `out`. `stack` holds the states `q` saved; `depth` is how many forms
/// it is inside of.
pub const Interpreter = struct {
    file: *File,
    resources: Dict,
    state: State = .{},
    stack: std.ArrayList(State) = .empty,
    out: *std.ArrayList(Glyph),
    depth: u8 = 0,

    pub const run = interpreters.run;
};
