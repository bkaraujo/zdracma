//! The round state: how a distance goes to the grid. A distance keeps its sign; rounded, a distance that is not 0 may
//! become 0, never change sign (half grid and super: the smallest of their sign).

/// Where a distance goes: to the middle of a pixel, to a pixel, to half a pixel, down, up, nowhere, or as `Super` says.
pub const Mode = enum { half_grid, grid, double_grid, down, up, off, super, super_45 };

/// Super rounding in 26.6: the grid's `period`, where it starts (`phase`) and from where it rounds up (`threshold`).
pub const Super = struct {
    period: i32 = 64,
    phase: i32 = 0,
    threshold: i32 = 0,

    /// From the selector of `SROUND` (`grid` 1 pixel in 2.14) or `S45ROUND` (`grid` √2/2).
    pub fn of(grid: i32, selector: i32) Super {
        const period: i32 = switch (selector & 0xC0) {
            0 => @divTrunc(grid, 2),
            0x80 => grid * 2,
            else => grid,
        };
        const phase = @divTrunc(period * ((selector & 0x30) >> 4), 4);
        const steps = selector & 0x0F;
        const threshold = if (steps == 0) period - 1 else @divTrunc((steps - 4) * period, 8);
        return .{ .period = period >> 8, .phase = phase >> 8, .threshold = threshold >> 8 };
    }
};

pub fn apply(mode: Mode, super: Super, distance: i32) i32 {
    const magnitude: i32 = if (distance >= 0) distance else 0 -% distance;

    const fixed = @import("infrastructure/ui/gfx/font/hint/fixed.zig");
    const result = switch (mode) {
        .off => magnitude,
        .grid => fixed.round(magnitude),
        .half_grid => fixed.floor(magnitude) +% 32,
        .down => fixed.floor(magnitude),
        .up => fixed.ceiling(magnitude),
        .double_grid => (magnitude +% 16) & -32,
        .super => (magnitude +% (super.threshold - super.phase)) & -super.period,
        .super_45 => @divTrunc(magnitude +% (super.threshold - super.phase), super.period) * super.period,
    };
    return signed(mode, super, result, distance >= 0);
}

/// The sign back; past 0, the smallest of the sign: 0, half a pixel or the phase.
fn signed(mode: Mode, super: Super, result: i32, positive: bool) i32 {
    const offset = switch (mode) {
        .super, .super_45 => super.phase,
        else => 0,
    };
    const least: i32 = switch (mode) {
        .half_grid => 32,
        .super, .super_45 => super.phase,
        else => 0,
    };
    const value = result +% offset;
    if (positive) return if (value < 0) least else value;
    return if (value < 0) -least else 0 -% value;
}
