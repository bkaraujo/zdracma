//! What the window reads from properties of the root window: the scale the desktop asks for (`Xft.dpi` in the
//! resources).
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
