//! A business limit, declared once in the domain: the code checks with it and the build reads it (`build/rules/limits.zig`):
//! it is listed in `docs/LIMITES.md` with the same numbers, and some rule of the domain applies it.

const std = @import("std");

/// `id`, `min` and `max` are written as literals, which is what the build reads.
pub const Limit = struct {
    id: []const u8,
    min: u32 = 0,
    /// Without one there is no ceiling.
    max: u32 = std.math.maxInt(u32),

    pub fn of(comptime spec: Limit) Limit {
        comptime if (spec.min > spec.max) @compileError("limit " ++ spec.id ++ ": min above max");
        return spec;
    }

    pub fn under(self: Limit, value: usize) bool {
        return value < self.min;
    }

    pub fn over(self: Limit, value: usize) bool {
        return value > self.max;
    }

    pub fn holds(self: Limit, value: usize) bool {
        return !self.under(value) and !self.over(value);
    }
};
