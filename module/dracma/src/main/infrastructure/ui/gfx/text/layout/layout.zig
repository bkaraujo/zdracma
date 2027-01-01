//! The functions of `gfx/text/layout`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const commands = @import("infrastructure/ui/gfx/commands.zig");
const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const Font = fonts.Font;
const types = @import("infrastructure/ui/gfx/text/layout/types.zig");
const Align = types.Align;
const Break = types.Break;
const Builder = types.Builder;
const Ellipsis = types.Ellipsis;
const Item = types.Item;
const Kind = types.Kind;
const Laid = types.Laid;
const Options = types.Options;
const measures = @import("infrastructure/ui/gfx/text/measure.zig");
const Style = measures.Style;

/// The width of a line with no limit, 26.6.
const unlimited = std.math.maxInt(i64);

pub fn of(font: *const Font, style: Style) fonts.Error!Ellipsis {
    const single = font.glyphIndex(0x2026);
    const glyph = if (single != 0) single else font.glyphIndex('.');
    const count: u8 = if (single != 0) 1 else 3;
    const advance = try measures.advance(font, style, glyph);
    const between = measures.kerning(font, style, glyph, glyph);
    return .{ .glyph = glyph, .count = count, .advance = advance, .between = between, .width = count * advance + (count - 1) * between };
}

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
pub fn widthOf(items: []const Item, start: usize, end: usize) i64 {
    var pen: i64 = 0;
    for (items[start..end], start..) |item, index| pen += item.advance + item.kern * @intFromBool(index > start);
    return pen;
}

/// The line from `start`: up to a line break, or broken after the last space before the pen passes `limit`, or
/// between characters when a word alone does not fit; at least one item when there is any. Spaces never pass the
/// limit, so the next line never starts with the ones of an automatic break; after a line break it keeps its own.
pub fn nextLine(items: []const Item, start: usize, limit: i64) Break {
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
pub fn trimEnd(items: []const Item, start: usize, end: usize) usize {
    var at = end;
    while (at > start and items[at - 1].kind == .space) at -= 1;
    return at;
}

pub fn alignOffset(alignment: Align, reference: i32, width: i32) i32 {
    return switch (alignment) {
        .left => 0,
        .center => @divFloor(reference -| width, 2),
        .right => reference -| width,
    };
}
