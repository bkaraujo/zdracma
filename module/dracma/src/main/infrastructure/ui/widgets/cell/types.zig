//! The types of `widgets/cell`. The functions are in `cell.zig`; a type names the ones that are its methods.
const cell = @import("infrastructure/ui/widgets/cell/cell.zig");

/// What the person did with the cell: still typing, confirmed (staying, moving, or for the cells after it), or gave up.
pub const Move = enum { none, stay, up, down, left, right, following, cancel };

/// The cell being edited and what is typed in it; the screen keeps it.
pub const Editing = struct {
    row: usize,
    column: usize,
    cents: i64,
    /// Marked: the first digit typed replaces the figure.
    fresh: bool = true,
    /// Takes the keyboard on the next frame.
    claim: bool = true,
    /// Scrolls the grid to show it on the next frame.
    reveal: bool = true,
    move: Move = .none,

    pub const reopen = cell.reopen;
};
