//! The types of `widgets/money`. The functions are in `money.zig`; a type names the ones that are its methods.
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const money_of = @import("infrastructure/ui/widgets/money/money.zig");

/// How the field is laid out and which amounts it takes.
pub const Options = struct {
    width: uis.Size = .{ .grow = 1 },
    /// Whether `-` is taken.
    signed: bool = true,
};

/// What happened to the field on this frame: its amount changed, Enter was pressed, and whether it has the keyboard.
pub const Result = struct { changed: bool = false, submitted: bool = false, focused: bool = false };

/// Room for the longest amount: sign, 15 digits and dots, comma and cents.
pub const Buffer = [32]u8;

/// An amount being read: reais, then cents after the comma.
pub const Reading = struct {
    whole: i64 = 0,
    cents: i64 = 0,
    /// Digits after the comma, once there is one.
    places: ?u8 = null,
    digits: usize = 0,
    negative: bool = false,

    pub const step = money_of.step;
};
