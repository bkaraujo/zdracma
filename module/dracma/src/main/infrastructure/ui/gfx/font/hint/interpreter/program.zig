//! The methods of `Program`.
const types = @import("infrastructure/ui/gfx/font/hint/interpreter/types.zig");
const Program = types.Program;

pub fn code(self: *const Program) []const u8 {
    return self.codes[@intFromEnum(self.range)];
}
