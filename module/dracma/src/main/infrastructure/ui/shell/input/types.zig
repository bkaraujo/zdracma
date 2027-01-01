//! The types of `shell/input`. The functions are in `input.zig`; a type names the ones that are its methods.
const input = @import("infrastructure/ui/shell/input/input.zig");

/// What the wheel moved short of a pixel, in 1/64: a slow swipe adds up instead of being lost.
pub const Carry = struct {
    x: i32 = 0,
    y: i32 = 0,
    /// How many times farther than the platform says the wheel moves (Configuração).
    factor: u8 = 1,
    /// What a swipe with Control moved short of a step of the font.
    swiped: i32 = 0,

    /// How far a swipe goes for each step of the font, in 1/64 of a pixel.
    pub const swipe = 24 * 64;

    pub const grown = input.grown;
};
