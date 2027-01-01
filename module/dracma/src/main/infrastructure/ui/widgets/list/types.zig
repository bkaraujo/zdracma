//! The types of `widgets/list`.
const uis = @import("infrastructure/ui/toolkit.zig").ui;

/// How far down a list is scrolled, in physical pixels; the app keeps it between frames.
pub const Scroll = struct { offset: i32 = 0 };

/// The rows to describe, `first` to before `end`.
pub const Range = struct { first: usize, end: usize };

/// The size of the list, and whether it has a scroll bar (it is then closed with `endBar`) and a border.
pub const Options = struct { height: uis.Size = .{ .grow = 1 }, width: uis.Size = .{ .grow = 1 }, bar: bool = false, border: bool = false };

/// How many rows and how high each is (physical pixels).
pub const Rows = struct { count: usize, height: i32 };
