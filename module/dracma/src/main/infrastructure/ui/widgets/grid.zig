//! A grid of figures: a column of names that stays, then columns of one width (the months) that share the room
//! left (never narrower than `cell_width`) and, when they don't fit, scroll sideways under their titles. The wheel
//! scrolls it both ways (sideways by the wheel's side move); a bar under it, when the columns don't fit, shows where
//! it is and takes a click or a drag. A click on a cell says which; a cell being edited holds an editor (`cell.zig`), and
//! the grid scrolls to show it when it opens or moves.
//!
//! The interface of `widgets/grid/`, read as `widgets.grid`.
pub const Folding = @import("infrastructure/ui/widgets/folding.zig").Folding;
const grid_of = @import("infrastructure/ui/widgets/grid/grid.zig");
pub const grid = grid_of.grid;
const types = @import("infrastructure/ui/widgets/grid/types.zig");
pub const Branch = types.Branch;
pub const Cell = types.Cell;
pub const Pick = types.Pick;
pub const Row = types.Row;
pub const Scroll = types.Scroll;
pub const Spec = types.Spec;
