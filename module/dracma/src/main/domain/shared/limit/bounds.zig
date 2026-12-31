//! The functions of `Limit`: declaring one, and whether a value is in it.
const Limit = @import("domain/shared/limit/types.zig").Limit;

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
