//! The methods of `Components`.
const bytes = @import("infrastructure/ui/gfx/font/bytes.zig");
const types = @import("infrastructure/ui/gfx/font/glyf/types.zig");
const Component = types.Component;
const Components = types.Components;
const more = types.more;

/// Flag of a component: instructions follow the last one.
pub const with_instructions = 0x100;

pub fn next(self: *Components) bytes.Error!?Component {
    if (self.flags & more == 0) return null;
    const flags = try bytes.int(u16, self.data, self.at);
    const glyph = try bytes.int(u16, self.data, self.at + 2);
    self.at += 4;
    self.flags = flags;

    const glyfs = @import("infrastructure/ui/gfx/font/glyf/glyf.zig");
    const offset = try glyfs.arguments(self.data, &self.at, flags);
    return .{ .glyph = glyph, .flags = flags, .arguments = offset, .matrix = try glyfs.scales(self.data, &self.at, flags) };
}

/// After the last component: the instructions, when its flags have `with_instructions`.
pub fn instructions(self: *const Components) bytes.Error![]const u8 {
    if (self.flags & with_instructions == 0) return &.{};
    return bytes.slice(self.data, self.at + 2, try bytes.int(u16, self.data, self.at));
}
