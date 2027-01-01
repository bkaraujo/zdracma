//! The functions of `platform/event`; the types name the ones that are their methods.
const types = @import("infrastructure/ui/platform/event/types.zig");
const Text = types.Text;

pub fn slice(self: *const Text) []const u8 {
    return self.bytes[0..self.len];
}
