//! The types of `gfx/damage`.
const std = @import("std");

const commands = @import("infrastructure/ui/gfx/commands.zig");
const Rect = commands.Rect;

pub const Rects = std.ArrayList(Rect);

/// When rectangles are merged, to draw fewer of them.
pub const Options = struct {
    /// Past this many rectangles, one: their union.
    max_rects: u8 = 8,
    /// Two rectangles merge when they overlap, touch or are up to `merge_gap` pixels apart.
    merge_gap: i32 = 8,
};

/// A command that paints: who it is and where.
pub const Mark = struct { hash: u64, area: Rect };

/// The indices of the previous marks with one hash, in order; `head` is the first not yet passed.
pub const Queue = struct { indices: std.ArrayList(u32) = .empty, head: usize = 0 };
