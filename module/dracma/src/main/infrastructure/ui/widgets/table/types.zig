//! The types of `widgets/table`. The functions are in `table.zig`; a type names the ones that are its methods.
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const table = @import("infrastructure/ui/widgets/table/table.zig");

/// A column of a table: its title in the header, and how its cells are laid out.
pub const Column = struct {
    title: []const u8,
    /// A fixed one is in logical pixels, as the columns are constants: `size` is what the layout takes.
    width: uis.Size = .{ .grow = 1 },
    alignment: uis.TextAlign = .left,

    pub const size = table.size;
};
