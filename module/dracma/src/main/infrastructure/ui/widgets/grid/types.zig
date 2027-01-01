//! The types of `widgets/grid`.
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const cells = @import("infrastructure/ui/widgets/cell.zig");

/// `tint` fills the cell (a figure out of the usual).
pub const Cell = struct { text: []const u8, color: ?uis.Color = null, tint: ?uis.Color = null };

/// What a row of a tree is: a group, open or closed, or a row with nothing under it. `flat` rows are of no tree and keep
/// no room for the button.
pub const Branch = enum { flat, leaf, open, closed };

/// A row of the grid: its name, in the column that stays, and its figures.
pub const Row = struct {
    name: []const u8,
    branch: Branch = .flat,
    /// Steps of indent.
    depth: u8 = 0,
    strong: bool = false,
    cells: []const Cell,
};

/// The widths in logical pixels; a column of figures takes at least `cell_width`.
/// `edit` is the cell being edited, if any.
pub const Spec = struct {
    head: []const u8,
    titles: []const []const u8,
    name_width: i32 = 220,
    cell_width: i32 = 104,
    edit: ?*cells.Editing = null,
    /// Told the row of the group whose name or button was clicked.
    toggled: *?usize,
};

/// How far it is scrolled, physical pixels; the app keeps it.
pub const Scroll = struct { top: i32 = 0, left: i32 = 0 };

/// The cell clicked.
pub const Pick = struct { row: usize, column: usize };

/// Where the grid is scrolled, what it shows, and the sizes of its content and of the part in sight.
pub const Moving = struct { scroll: *Scroll, spec: Spec, content: [2]i32, seen: [2]i32 };

/// The rows in sight, from the one at the top, and `first`, the place of the top one among all.
pub const Visible = struct { rows: []const Row, first: usize };
