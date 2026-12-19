//! A part whose content goes up and down with the wheel when it is taller than the part: `begin` opens the part and,
//! in it, the content (`inner`, a box of the caller), `end` closes both. The offset is kept by the caller.
const std = @import("std");

const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;

/// `outer` takes the room it is given (its height grows); `inner` is the content, as tall as it needs.
pub fn begin(ui: *Ui, key: uis.Key, outer: uis.Box, inner: uis.Box, offset: *i32) !void {
    const id = try ui.open(key, outer);
    ui.clip();
    const wheel = ui.takeScroll(id)[1];
    const seen = if (ui.rectOf(id)) |rect| rect.h - outer.padding.top - outer.padding.bottom else 0;
    const content = if (ui.rectOf(id.child("inner"))) |rect| rect.h else 0;
    offset.* = std.math.clamp(offset.* +| wheel, 0, @max(content - seen, 0));
    ui.shape().scroll = .{ 0, offset.* };
    _ = try ui.open(.{ .name = "inner" }, inner);
}

pub fn end(ui: *Ui) !void {
    try ui.close();
    try ui.close();
}
