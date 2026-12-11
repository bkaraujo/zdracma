//! `GtkGrid` of GTK 4: children in rows and columns.

const widget = @import("gtk/4/gtk_widget.zig");

pub const Grid = opaque {};

pub const PositionType = enum(c_int) { left, right, top, bottom };

pub extern fn gtk_grid_new() *Grid;
pub extern fn gtk_grid_attach(grid: *Grid, child: *widget.Widget, column: c_int, row: c_int, width: c_int, height: c_int) void;
pub extern fn gtk_grid_attach_next_to(
    grid: *Grid,
    child: *widget.Widget,
    sibling: ?*widget.Widget,
    side: PositionType,
    width: c_int,
    height: c_int,
) void;
pub extern fn gtk_grid_get_child_at(grid: *Grid, column: c_int, row: c_int) ?*widget.Widget;
pub extern fn gtk_grid_remove(grid: *Grid, child: *widget.Widget) void;
pub extern fn gtk_grid_insert_row(grid: *Grid, position: c_int) void;
pub extern fn gtk_grid_insert_column(grid: *Grid, position: c_int) void;
pub extern fn gtk_grid_remove_row(grid: *Grid, position: c_int) void;
pub extern fn gtk_grid_remove_column(grid: *Grid, position: c_int) void;
pub extern fn gtk_grid_set_row_spacing(grid: *Grid, spacing: c_uint) void;
pub extern fn gtk_grid_set_column_spacing(grid: *Grid, spacing: c_uint) void;
pub extern fn gtk_grid_set_row_homogeneous(grid: *Grid, homogeneous: c_int) void;
pub extern fn gtk_grid_set_column_homogeneous(grid: *Grid, homogeneous: c_int) void;
