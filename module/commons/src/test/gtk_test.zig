const std = @import("std");
const gtk = @import("gtk.zig");

test "every class of the binding compiles with its declarations" {
    inline for (comptime std.meta.declarations(gtk)) |decl| {
        std.testing.refAllDecls(@field(gtk, decl));
    }
}

test "enums match the headers of GTK 4" {
    try std.testing.expectEqual(1, @intFromEnum(gtk.widget.Orientation.vertical));
    try std.testing.expectEqual(3, @intFromEnum(gtk.widget.Align.center));
    try std.testing.expectEqual(3, @intFromEnum(gtk.grid.PositionType.bottom));
    try std.testing.expectEqual(2, @intFromEnum(gtk.label.WrapMode.word_char));
    try std.testing.expectEqual(3, @intFromEnum(gtk.label.EllipsizeMode.end));
    try std.testing.expectEqual(3, @intFromEnum(gtk.gesture.PropagationPhase.target));
}

test "the widget classes convert to GtkWidget and GtkWindow" {
    var box: usize = 0;
    const widget = gtk.widget.asWidget(@as(*gtk.box.Box, @ptrCast(&box)));
    try std.testing.expectEqual(@intFromPtr(&box), @intFromPtr(widget));
    const window = gtk.window.asWindow(@as(*gtk.window.ApplicationWindow, @ptrCast(&box)));
    try std.testing.expectEqual(@intFromPtr(&box), @intFromPtr(window));
    const controller = gtk.gesture.asController(@as(*gtk.gesture.GestureClick, @ptrCast(&box)));
    try std.testing.expectEqual(@intFromPtr(&box), @intFromPtr(controller));
}
