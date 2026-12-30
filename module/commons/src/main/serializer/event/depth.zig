//! The functions of `Depth`, which keeps an emitter within `max_depth`.
const types = @import("serializer/event/types.zig");

pub fn enter(self: *types.Depth) error{Syntax}!void {
    if (self.open == types.max_depth) return error.Syntax;
    self.open += 1;
}

pub fn leave(self: *types.Depth) void {
    self.open -= 1;
}
