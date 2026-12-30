//! The types of `pdf/budget`. The functions are in `budget.zig`; a type names the ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const budgets = @import("pdf/budget/budget.zig");

/// The most that reading one document may spend.
pub const Limits = struct {
    /// Bytes asked from the allocator: what is decoded, the objects, the glyphs, the maps and the widths of the fonts. What
    /// is let go is not given back, as the arena doesn't either.
    memory: usize = 128 << 20,
    /// Bytes read, those read again included, and entries gone through that ask no memory.
    work: usize = 128 << 20,
};

/// Must not move once `allocator` was called.
pub const Budget = struct {
    child: Allocator,
    memory: usize,
    work: usize,
    /// The memory ran out: the `OutOfMemory` that follows is of the document, not of the system.
    exhausted: bool = false,
    /// That of the inflater, asked once.
    window: []u8 = &.{},

    pub const init = budgets.init;
    pub const allocator = budgets.allocator;
    pub const spend = budgets.spend;
    pub const inflating = budgets.inflating;
};
