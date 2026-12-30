//! Text in lines: broken after spaces and at line breaks, cut with an ellipsis, aligned, and placed glyph by glyph
//! at a quarter of a pixel. One font, no shaping: precomposed accents draw as they are, combining marks as glyphs of
//! their own. The pen sums are the ones of `measure`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const commands = @import("infrastructure/ui/gfx/commands.zig");
const Rect = commands.Rect;
const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const Font = fonts.Font;
const measures = @import("infrastructure/ui/gfx/text/measure.zig");
pub const Style = measures.Style;

/// Where a line goes in `max_width`, or in the widest line without one.
pub const Align = enum { left, center, right };

/// How a text is broken, cut and aligned.
pub const Options = struct {
    /// Physical pixels; null is one line with no limit. Zero or less: nothing fits, so one line, empty or an ellipsis.
    max_width: ?i32 = null,
    /// 0 is no limit.
    max_lines: u16 = 0,
    wrap: bool = true,
    /// On the last line kept, when text is left out or the line does not fit.
    ellipsis: bool = true,
    alignment: Align = .left,
};

/// A glyph to draw: pen at `x` and `subpixel` quarters, baseline at `y`, and the pixels it may touch; relative to the
/// top left of the block.
pub const Placed = struct { glyph: u16, x: i32, y: i32, subpixel: u2, bounds: Rect };

/// `width`: of the widest line; `height`: of all the lines; `truncated`: text left out or wider than `max_width`.
pub const Laid = struct { glyphs: []const Placed, width: i32, height: i32, lines: u16, truncated: bool };

/// The width of a line with no limit, 26.6.
const unlimited = std.math.maxInt(i64);

/// How far above and below its scaled outline the hinting may take a glyph, in pixels: it fits heights to whole pixels
/// (at 16 px, capitals of 11 become 12) and moves accents apart. In x it moves nothing.
const hinting_room = 2;

/// What a code point is to the line: a tab is a space, "\r" a newline.
const Kind = enum { glyph, space, newline };

/// A code point: its glyph, how far it moves the pen and the kerning with the one before it, 26.6.
const Item = struct { glyph: u16, kind: Kind, advance: i64, kern: i64 };

/// Items `[start, end)`, the pen after them (and after the ellipsis, when it has one).
const Line = struct { start: usize, end: usize, width: i64, ellipsis: bool };

/// "…", or "..." in a font without it.
const Ellipsis = struct {
    glyph: u16,
    count: u8,
    advance: i64,
    /// Kerning between two of its glyphs.
    between: i64,
    width: i64,

    fn of(font: *const Font, style: Style) fonts.Error!Ellipsis {
        const single = font.glyphIndex(0x2026);
        const glyph = if (single != 0) single else font.glyphIndex('.');
        const count: u8 = if (single != 0) 1 else 3;
        const advance = try measures.advance(font, style, glyph);
        const between = measures.kerning(font, style, glyph, glyph);
        return .{ .glyph = glyph, .count = count, .advance = advance, .between = between, .width = count * advance + (count - 1) * between };
    }
};

/// Where a line stops: `end` of its items, `next` where the next starts, `forced` by a line break.
const Break = struct { end: usize, next: usize, forced: bool };

pub fn layout(scratch: Allocator, font: *const Font, style: Style, text: []const u8, options: Options) !Laid {
    const nothing_fits = if (options.max_width) |width| width <= 0 else false;
    const limit: i64 = if (options.max_width) |width| @as(i64, width) * commands.one else unlimited;
    var builder: Builder = .{
        .font = font,
        .style = style,
        .options = options,
        .items = try decode(scratch, font, style, text),
        .ellipsis = try .of(font, style),
        .limit = limit,
        .wrap_limit = if (options.wrap and !nothing_fits) limit else unlimited,
        .most = if (nothing_fits) 1 else mostLines(options.max_lines),
    };
    try builder.breakLines(scratch);
    return builder.place(scratch);
}

/// A glyph command for each glyph of `laid`, its block's top left at `origin`.
// parameters: 6
pub fn emit(list: *commands.List, scratch: Allocator, laid: Laid, style: Style, origin: [2]i32, color: commands.Color) !void {
    for (laid.glyphs) |placed| {
        const key: commands.GlyphKey = .{
            .font = style.font,
            .glyph = placed.glyph,
            .size = style.size,
            .scale = style.scale,
            .subpixel = placed.subpixel,
        };
        var bounds = placed.bounds;
        bounds.x +|= origin[0];
        bounds.y +|= origin[1];
        try list.glyph(scratch, .{ .key = key, .origin = .{ origin[0] +| placed.x, origin[1] +| placed.y }, .bounds = bounds, .color = color });
    }
}

fn mostLines(max_lines: u16) usize {
    return if (max_lines == 0) std.math.maxInt(usize) else max_lines;
}

/// The items of `text`; "\r\n" and "\r" are line breaks as "\n", a tab is a space.
fn decode(scratch: Allocator, font: *const Font, style: Style, text: []const u8) ![]Item {
    var items: std.ArrayList(Item) = try .initCapacity(scratch, text.len);
    var index: usize = 0;
    var previous: u16 = 0;
    while (index < text.len) {
        const code_point = measures.next(text, &index);
        if (code_point == '\r' and index < text.len and text[index] == '\n') index += 1;
        const kind = kindOf(code_point);
        const glyph = measures.glyphOf(font, code_point);
        const advance = if (kind == .newline) 0 else try measures.advance(font, style, glyph);
        items.appendAssumeCapacity(.{ .glyph = glyph, .kind = kind, .advance = advance, .kern = measures.kerning(font, style, previous, glyph) });
        previous = glyph;
    }
    return items.items;
}

fn kindOf(code_point: u21) Kind {
    return switch (code_point) {
        '\n', '\r' => .newline,
        ' ', '\t' => .space,
        else => .glyph,
    };
}

/// The pen after items `[start, end)`, with no kerning before the first.
fn widthOf(items: []const Item, start: usize, end: usize) i64 {
    var pen: i64 = 0;
    for (items[start..end], start..) |item, index| pen += item.advance + item.kern * @intFromBool(index > start);
    return pen;
}

/// The line from `start`: up to a line break, or broken after the last space before the pen passes `limit`, or
/// between characters when a word alone does not fit; at least one item when there is any. Spaces never pass the
/// limit, so the next line never starts with the ones of an automatic break; after a line break it keeps its own.
fn nextLine(items: []const Item, start: usize, limit: i64) Break {
    var pen: i64 = 0;
    var opportunity: ?usize = null;
    for (items[start..], start..) |item, index| {
        if (item.kind == .newline) return .{ .end = index, .next = index + 1, .forced = true };
        pen += item.advance + item.kern * @intFromBool(index > start);
        if (item.kind == .space) opportunity = index + 1;
        if (item.kind == .glyph and pen > limit) {
            const at = opportunity orelse @max(index, start + 1);
            return .{ .end = at, .next = at, .forced = false };
        }
    }
    return .{ .end = items.len, .next = items.len, .forced = false };
}

/// `end` with the spaces before it left out.
fn trimEnd(items: []const Item, start: usize, end: usize) usize {
    var at = end;
    while (at > start and items[at - 1].kind == .space) at -= 1;
    return at;
}

fn alignOffset(alignment: Align, reference: i32, width: i32) i32 {
    return switch (alignment) {
        .left => 0,
        .center => @divFloor(reference -| width, 2),
        .right => reference -| width,
    };
}

/// The work of one `layout`: it breaks the items into lines, then places the glyphs. Lives in the scratch arena.
const Builder = struct {
    font: *const Font,
    style: Style,
    options: Options,
    items: []const Item,
    ellipsis: Ellipsis,
    /// `max_width` in 26.6.
    limit: i64,
    /// Where lines break: `limit`, or none without wrapping.
    wrap_limit: i64,
    most: usize,
    lines: std.ArrayList(Line) = .empty,
    truncated: bool = false,

    fn breakLines(self: *Builder, scratch: Allocator) !void {
        var start: usize = 0;
        while (true) {
            const found = nextLine(self.items, start, self.wrap_limit);
            const done = !found.forced and found.next >= self.items.len;
            const last = done or self.lines.items.len + 1 >= self.most;
            try self.lines.append(scratch, self.finish(start, trimEnd(self.items, start, found.end), last and !done));
            if (last) return;
            start = found.next;
        }
    }

    /// The line of items `[start, end)`, cut to fit with an ellipsis when it does not, or when text after it is
    /// `dropped`.
    fn finish(self: *Builder, start: usize, end: usize, dropped: bool) Line {
        const width = widthOf(self.items, start, end);
        const over = width > self.limit;
        self.truncated = self.truncated or dropped or over;
        if (!self.options.ellipsis or !(dropped or over)) return .{ .start = start, .end = end, .width = width, .ellipsis = false };
        return self.cut(start, end);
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

    fn place(self: *const Builder, scratch: Allocator) !Laid {
        const metrics = measures.lineMetrics(self.font, self.style);
        var widest: i32 = 0;
        for (self.lines.items) |line| widest = @max(widest, measures.pixelsUp(line.width));
        const reference = self.options.max_width orelse widest;
        var placed: std.ArrayList(Placed) = .empty;
        for (self.lines.items, 0..) |line, number| {
            const offset = alignOffset(self.options.alignment, reference, measures.pixelsUp(line.width));
            const baseline = std.math.lossyCast(i32, @as(i64, metrics.height) * @as(i64, @intCast(number)) + metrics.ascent);
            try self.placeLine(scratch, &placed, line, .{ offset, baseline });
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
            try self.put(scratch, placed, item.glyph, pen, at);
            pen += item.advance;
        }
        if (!line.ellipsis) return;
        const ellipsis = self.ellipsis;
        if (line.end > line.start) pen += measures.kerning(self.font, self.style, self.items[line.end - 1].glyph, ellipsis.glyph);
        for (0..ellipsis.count) |n| {
            pen += ellipsis.between * @intFromBool(n > 0);
            try self.put(scratch, placed, ellipsis.glyph, pen, at);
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
        const area = self.bounds(box, subpixel, .{ x, at[1] });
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
};
