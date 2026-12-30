//! The types of `pdf/filter`. The functions are in the other files of the directory; a type names the ones that are its
//! methods.
const filters = @import("pdf/filter/filter.zig");
const predictor = @import("pdf/filter/predictor.zig");
const Value = @import("pdf/object/types.zig").Value;

/// One value or a list of them.
pub const Listed = struct {
    single: [1]Value = undefined,
    many: ?[]const Value = null,

    pub const items = filters.items;
};

/// Bytes of a pixel, at least one, and of a row without the byte of its filter.
pub const Shape = struct { pixel: usize, row: usize };

/// The bytes already decoded that a filter predicts one from: a pixel to the left, a row up, and both. Outside of the
/// image they are zero.
pub const Neighbours = struct {
    left: u8,
    up: u8,
    corner: u8,

    pub const predicted = predictor.predicted;
};
