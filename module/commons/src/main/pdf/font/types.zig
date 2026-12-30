//! The types of `pdf/font`: what each code of a font shows and how wide it is. The functions are in the other files of the
//! directory; a type names the ones that are its methods.
const std = @import("std");

const Budget = @import("pdf/budget/types.zig").Budget;
const cmaps = @import("pdf/font/cmap.zig");
const fonts = @import("pdf/font/font.zig");
const measures = @import("pdf/font/widths.zig");
const Value = @import("pdf/object/types.zig").Value;

/// The text of each code, in UTF-8; a code may stand for more than one character.
pub const Map = std.array_hash_map.Auto(u32, []const u8);

/// Fills `map` as the operators of the stream come, each after its operands.
pub const MapReader = struct {
    budget: *Budget,
    a: std.mem.Allocator,
    map: Map = .empty,
    /// The operands since the last operator.
    pending: std.ArrayList(Value) = .empty,

    pub const operator = cmaps.operator;
};

/// In units of the text space, for a size of one; `other` is that of the codes not in `by_code`.
pub const Widths = struct {
    by_code: std.array_hash_map.Auto(u32, f64) = .empty,
    other: f64 = 0.5,

    pub const of = measures.of;
};

/// A font as `load` leaves it: `unicode`, its `/ToUnicode`, comes before `codes`.
pub const Font = struct {
    /// Composite fonts have codes of two bytes.
    wide: bool = false,
    unicode: Map = .empty,
    /// Of the simple fonts without a map.
    codes: [256]u21,
    widths: Widths = .{},

    pub const size = fonts.size;
    pub const text = fonts.text;
    pub const width = fonts.width;
    pub const space = fonts.space;
};
