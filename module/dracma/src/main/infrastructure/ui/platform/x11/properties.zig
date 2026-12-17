//! What the window reads from properties of the root window: the scale the desktop asks for (`Xft.dpi` in the
//! resources), and the keyboard's layout as XKB names it (`_XKB_RULES_NAMES`: rules, model, layout, variant, options).
const std = @import("std");

/// The scale in 1/120 of the `Xft.dpi` of the resources (96 is 100%); 120 when it says none.
pub fn scale(resources: []const u8) u16 {
    var lines = std.mem.splitScalar(u8, resources, '\n');
    while (lines.next()) |line| {
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
        if (!std.mem.eql(u8, std.mem.trim(u8, line[0..colon], " \t"), "Xft.dpi")) continue;
        const value = std.mem.trim(u8, line[colon + 1 ..], " \t\r");
        const dpi = std.fmt.parseFloat(f32, value) catch return 120;
        if (dpi < 24 or dpi > 960) return 120;
        return @intFromFloat(@round(dpi * 120 / 96));
    }
    return 120;
}

/// The five names XKB builds a keymap from; an empty one is XKB's default.
pub const Names = [5][]const u8;

/// The names of `_XKB_RULES_NAMES` (strings one after the other, each ended by a NUL); the ones missing are empty.
pub fn rulesNames(value: []const u8) Names {
    var names: Names = @splat("");
    var at: usize = 0;
    for (&names) |*name| {
        if (at >= value.len) break;
        const end = std.mem.indexOfScalarPos(u8, value, at, 0) orelse value.len;
        name.* = value[at..end];
        at = end + 1;
    }
    return names;
}
