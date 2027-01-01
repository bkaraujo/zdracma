//! The methods of `Builder`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const commands = @import("infrastructure/ui/gfx/commands.zig");
const Rect = commands.Rect;
const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const layout_of = @import("infrastructure/ui/gfx/text/layout/layout.zig");
const types = @import("infrastructure/ui/gfx/text/layout/types.zig");
const Builder = types.Builder;
const Laid = types.Laid;
const Line = types.Line;
const Placed = types.Placed;
const measures = @import("infrastructure/ui/gfx/text/measure.zig");

/// How far above and below its scaled outline the hinting may take a glyph, in pixels: it fits heights to whole pixels
/// (at 16 px, capitals of 11 become 12) and moves accents apart. In x it moves nothing.
const hinting_room = 2;

pub fn breakLines(self: *Builder, scratch: Allocator) !void {
    var start: usize = 0;
    while (true) {
        const found = layout_of.nextLine(self.items, start, self.wrap_limit);
        const done = !found.forced and found.next >= self.items.len;
        const last = done or self.lines.items.len + 1 >= self.most;
        try self.lines.append(scratch, finish(self, start, layout_of.trimEnd(self.items, start, found.end), last and !done));
        if (last) return;
        start = found.next;
    }
}

/// The line of items `[start, end)`, cut to fit with an ellipsis when it does not, or when text after it is
/// `dropped`.
fn finish(self: *Builder, start: usize, end: usize, dropped: bool) Line {
    const width = layout_of.widthOf(self.items, start, end);
    const over = width > self.limit;
    self.truncated = self.truncated or dropped or over;
    if (!self.options.ellipsis or !(dropped or over)) return .{ .start = start, .end = end, .width = width, .ellipsis = false };
    return cut(self, start, end);
}

/// Up to the last glyph after which the ellipsis fits; empty when not even the ellipsis does.
fn cut(self: *const Builder, start: usize, end: usize) Line {
    const ellipsis = self.ellipsis;
    if (ellipsis.width > self.limit) return .{ .start = start, .end = start, .width = 0, .ellipsis = false };
    var best: Line = .{ .start = start, .end = start, .width = ellipsis.width, .ellipsis = true };
    var pen: i64 = 0;
    for (self.items[start..end], start..) |item, index| {
        pen += item.advance + item.kern * @intFromBool(index > start);
        const total = pen + measures.kerning(self.font, self.style, item.glyph, ellipsis.glyph) + ellipsis.width;
        if (item.kind == .glyph and total <= self.limit) best = .{ .start = start, .end = index + 1, .width = total, .ellipsis = true };
    }
    return best;
}

pub fn place(self: *const Builder, scratch: Allocator) !Laid {
    const metrics = measures.lineMetrics(self.font, self.style);
    var widest: i32 = 0;
    for (self.lines.items) |line| widest = @max(widest, measures.pixelsUp(line.width));
    const reference = self.options.max_width orelse widest;
    var placed: std.ArrayList(Placed) = .empty;
    for (self.lines.items, 0..) |line, number| {
        const offset = layout_of.alignOffset(self.options.alignment, reference, measures.pixelsUp(line.width));
        const baseline = std.math.lossyCast(i32, @as(i64, metrics.height) * @as(i64, @intCast(number)) + metrics.ascent);
        try placeLine(self, scratch, &placed, line, .{ offset, baseline });
    }
    const count = self.lines.items.len;
    return .{
        .glyphs = placed.items,
        .width = widest,
        .height = std.math.lossyCast(i32, @as(i64, metrics.height) * @as(i64, @intCast(count))),
        .lines = std.math.lossyCast(u16, count),
        .truncated = self.truncated,
    };
}

/// `at`: the line's left edge and baseline, in pixels.
fn placeLine(self: *const Builder, scratch: Allocator, placed: *std.ArrayList(Placed), line: Line, at: [2]i32) !void {
    var pen: i64 = 0;
    for (self.items[line.start..line.end], line.start..) |item, index| {
        pen += item.kern * @intFromBool(index > line.start);
        try put(self, scratch, placed, item.glyph, pen, at);
        pen += item.advance;
    }
    if (!line.ellipsis) return;
    const ellipsis = self.ellipsis;
    if (line.end > line.start) pen += measures.kerning(self.font, self.style, self.items[line.end - 1].glyph, ellipsis.glyph);
    for (0..ellipsis.count) |n| {
        pen += ellipsis.between * @intFromBool(n > 0);
        try put(self, scratch, placed, ellipsis.glyph, pen, at);
        pen += ellipsis.advance;
    }
}

/// `glyph` with its pen at `pen` (26.6) from `at`, rounded to the quarter of a pixel; none when it has no outline.
// parameters: 6
fn put(self: *const Builder, scratch: Allocator, placed: *std.ArrayList(Placed), glyph: u16, pen: i64, at: [2]i32) !void {
    const box = try self.font.box(glyph) orelse return;
    const quarters = (pen + 8) >> 4;
    const subpixel: u2 = @intCast(quarters & 3);
    const x = std.math.lossyCast(i32, (quarters >> 2) + at[0]);
    const area = bounds(self, box, subpixel, .{ x, at[1] });
    try placed.append(scratch, .{ .glyph = glyph, .x = x, .y = at[1], .subpixel = subpixel, .bounds = area });
}

/// The pixels the rasterizer may cover for `box` with the pen at `pen`, its subpixel included: rounded out, with room
/// for the hinting. What the glyph draws outside is cut.
fn bounds(self: *const Builder, box: fonts.Box, subpixel: u2, pen: [2]i32) Rect {
    const shift = @as(i64, subpixel) * 16;
    const left = (measures.scaled(self.font, self.style, box.x_min) + shift) >> 6;
    const right = (measures.scaledUp(self.font, self.style, box.x_max) + shift + commands.one - 1) >> 6;
    const top = measures.pixelsUp(measures.scaledUp(self.font, self.style, box.y_max)) +| hinting_room;
    const bottom = (measures.scaled(self.font, self.style, box.y_min) >> 6) - hinting_room;
    return .{
        .x = std.math.lossyCast(i32, pen[0] + left),
        .y = pen[1] -| top,
        .w = std.math.lossyCast(i32, right - left),
        .h = std.math.lossyCast(i32, top - bottom),
    };
}
