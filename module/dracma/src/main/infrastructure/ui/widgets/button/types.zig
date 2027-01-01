//! The types of `widgets/button`.
const uis = @import("infrastructure/ui/toolkit.zig").ui;

/// `danger`: what deletes, in red.
pub const Kind = enum { primary, secondary, quiet, danger };

/// `dense` is smaller, for the tools on a table's row.
pub const Options = struct {
    kind: Kind = .secondary,
    width: uis.Size = .fit,
    dense: bool = false,
    /// What can't be done yet: drawn faded, it takes no click and no keyboard.
    off: bool = false,
};

/// A box to check and its text; `width`: of the two, the text cut to it.
pub const Check = struct { text: []const u8, width: uis.Size = .fit };
