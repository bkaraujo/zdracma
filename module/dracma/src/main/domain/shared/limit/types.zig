//! The type of `shared/limit`. The functions are in `bounds.zig`; the type names the ones that are its methods.
const std = @import("std");

const bounds = @import("domain/shared/limit/bounds.zig");

/// `id`, `min` and `max` are written as literals, which is what the build reads.
pub const Limit = struct {
    id: []const u8,
    min: u32 = 0,
    /// Without one there is no ceiling.
    max: u32 = std.math.maxInt(u32),

    pub const of = bounds.of;
    pub const under = bounds.under;
    pub const over = bounds.over;
    pub const holds = bounds.holds;
};
