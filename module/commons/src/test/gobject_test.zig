const std = @import("std");
const g = @import("gtk/gobject.zig");

test "layouts match GLib" {
    try std.testing.expectEqual(24, @sizeOf(g.GObject));
    try std.testing.expectEqual(16, @sizeOf(g.GError));
    try std.testing.expectEqual(8, @sizeOf(g.GTypeInstance));
}
