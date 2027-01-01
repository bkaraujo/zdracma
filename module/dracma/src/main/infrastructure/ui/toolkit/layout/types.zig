//! The types of `toolkit/layout`. The functions are in `layout.zig`; a type names the ones that are its methods.
const std = @import("std");

const commands = @import("infrastructure/ui/gfx.zig").commands;
const Rect = commands.Rect;
const layout = @import("infrastructure/ui/toolkit/layout/layout.zig");

/// The index of no node: the parent of a root, or the end of a list of children.
pub const none: u32 = std.math.maxInt(u32);

/// The way the children of a box follow one another: side by side, or one under the other.
pub const Axis = enum { row, column };

/// `grow`: the weight of the room left it takes along its parent's axis; across, any weight fills the parent.
/// `upto`: grows by its weight, but to `most` pixels: it gives room up where its parent is narrow.
pub const Size = union(enum) { fit, fixed: i32, grow: u16, upto: struct { most: i32, weight: u16 = 1 } };

/// Where the children go along the axis when they leave room (no child grows).
pub const Justify = enum { start, center, end, between };

/// Where a child goes across the axis; `stretch` fills it.
pub const Align = enum { start, center, end, stretch };

/// The room between a box and its content, on each side, in physical pixels.
pub const Insets = struct {
    left: i32 = 0,
    top: i32 = 0,
    right: i32 = 0,
    bottom: i32 = 0,

    pub const all = layout.all;
    pub const symmetric = layout.symmetric;
};

/// How a box asks to be laid out.
pub const Box = struct {
    axis: Axis = .column,
    width: Size = .fit,
    height: Size = .fit,
    /// Bounds of the size, the padding included.
    min: [2]i32 = .{ 0, 0 },
    max: [2]i32 = .{ std.math.maxInt(i32), std.math.maxInt(i32) },
    padding: Insets = .{},
    gap: i32 = 0,
    justify: Justify = .start,
    /// How its children go across its axis.
    cross: Align = .start,
    /// What its own content needs (text, an image), inside the padding.
    content: [2]i32 = .{ 0, 0 },
    /// How far its children are moved up and left (the part scrolled out of sight).
    scroll: [2]i32 = .{ 0, 0 },
    /// Of a column: gives up height when it, with its siblings, does not fit in the parent, and its children scroll (`scroll`
    /// goes no further than the last of them).
    shrinks: bool = false,
    /// When it grows, it still needs what its children do, not only `min`.
    whole: bool = false,
    /// Out of its parent's flow: it covers the parent's whole rectangle (a dialog over the screen), and its parent
    /// neither makes room for it nor measures it.
    layer: bool = false,
};

// fields: 7
pub const Node = struct {
    box: Box,
    parent: u32 = none,
    first: u32 = none,
    last: u32 = none,
    next: u32 = none,
    /// What it needs, then where it is.
    need: [2]i32 = .{ 0, 0 },
    rect: Rect = .empty,
};

/// What is left along the axis once each child has what it needs, and the weights that share it; or what is `over`.
pub const Room = struct { left: i32, weights: u32, over: i32 };

/// The room left, handed out by weight; the last to grow takes what rounding left.
pub const Share = struct {
    left: i32,
    weights: u32,

    pub const take = layout.take;
    pub const capped = layout.capped;
};
