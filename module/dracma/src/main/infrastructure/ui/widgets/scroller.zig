//! A part whose content goes up and down with the wheel when it is taller than the part: `begin` opens the part and,
//! in it, the content (`inner`, a box of the caller), `end` closes both. The offset is kept by the caller.
//! `shrinking` opens a part that is as tall as its content while the column it is in has room, and gives way, scrolling,
//! when it has not; `endShrinking` closes it. It keeps no offset: it goes on from where its content was.
const std = @import("std");

const Rect = @import("infrastructure/ui/gfx/commands.zig").Rect;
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

/// What is described until `endShrinking` is named as if it were in the column itself, and laid out as there, `gap` apart.
/// With a `height` that grows, it takes the room left in the column too.
pub fn shrinking(ui: *Ui, gap: i32, height: uis.Size) !void {
    _ = try ui.open(.{ .within = "body" }, .{ .width = .{ .grow = 1 }, .height = height, .shrinks = true, .whole = true });
    ui.clip();
    _ = try ui.open(.{ .within = "content" }, .{ .width = .{ .grow = 1 }, .height = height, .gap = gap, .whole = true });
}

/// The wheel goes last, so a list inside takes it first. A part Tab went to is brought into sight.
pub fn endShrinking(ui: *Ui) !void {
    const content = ui.open_nodes.getLast();
    const seen = ui.rectOf(ui.marks.items[content].id);
    try ui.close();
    const body = ui.open_nodes.getLast();
    const id = ui.marks.items[body].id;
    // With nothing in it, it makes no gap in the column.
    ui.nodes.items[body].box.layer = ui.nodes.items[content].first == uis.none;
    const top = if (seen) |found| found.y else 0;
    if (ui.rectOf(id)) |rect| {
        const focus: u32 = ui.seen.get(ui.focus) orelse 0;
        const at = if (ui.input.tabbed and focus > content) ui.rectOf(ui.focus) else null;
        const moved = rect.y - top +| ui.takeScroll(id)[1] +| hidden(rect, at orelse rect);
        ui.nodes.items[body].box.scroll[1] = @max(moved, 0);
    }
    try ui.close();
}

/// How far down (up, negative) the content has to go for `part` to be in sight of `body`: its top first.
fn hidden(body: Rect, part: Rect) i32 {
    if (part.y < body.y) return part.y - body.y;
    return std.math.clamp(part.y + part.h - body.y - body.h, 0, part.y - body.y);
}
