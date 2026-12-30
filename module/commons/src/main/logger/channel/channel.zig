//! The functions of the port `Channel`.
const types = @import("logger/channel/types.zig");

pub fn write(self: types.Channel, line: []const u8) void {
    self.write_fn(self.context, line);
}

pub fn same(self: types.Channel, other: types.Channel) bool {
    return self.context == other.context and self.write_fn == other.write_fn;
}
