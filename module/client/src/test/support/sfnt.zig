//! Small TrueType fonts made up byte by byte, to reach each way a font can be read or be wrong.
//! Everything is allocated in the arena the test passes.
const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Table = struct { tag: *const [4]u8, data: []const u8 };

/// Big-endian bytes, appended.
pub const Bytes = struct {
    list: std.ArrayList(u8) = .empty,
    arena: Allocator,

    pub fn int(self: *Bytes, comptime T: type, value: T) void {
        var buffer: [@sizeOf(T)]u8 = undefined;
        std.mem.writeInt(T, &buffer, value, .big);
        self.list.appendSlice(self.arena, &buffer) catch @panic("out of memory");
    }

    pub fn ints(self: *Bytes, comptime T: type, values: []const T) void {
        for (values) |value| self.int(T, value);
    }

    pub fn raw(self: *Bytes, values: []const u8) void {
        self.list.appendSlice(self.arena, values) catch @panic("out of memory");
    }
};

/// A font file: the directory with `version`, then the tables in order.
pub fn file(arena: Allocator, version: u32, tables: []const Table) []const u8 {
    var out: Bytes = .{ .arena = arena };
    out.int(u32, version);
    out.ints(u16, &.{ @intCast(tables.len), 0, 0, 0 });
    var offset: u32 = 12 + 16 * @as(u32, @intCast(tables.len));
    for (tables) |table| {
        out.raw(table.tag);
        out.ints(u32, &.{ 0, offset, @intCast(table.data.len) });
        offset += @intCast(table.data.len);
    }
    for (tables) |table| out.raw(table.data);
    return out.list.items;
}

/// A point of a simple glyph.
pub const P = struct { x: i16, y: i16, on: bool = true };

/// A simple glyph with every coordinate as a 16-bit delta and no flag repeated; its box is the one of its points.
pub fn simple(arena: Allocator, contours: []const []const P) []const u8 {
    var out: Bytes = .{ .arena = arena };
    var box: [4]i16 = .{ std.math.maxInt(i16), std.math.maxInt(i16), std.math.minInt(i16), std.math.minInt(i16) };
    for (contours) |contour| for (contour) |point| {
        box = .{ @min(box[0], point.x), @min(box[1], point.y), @max(box[2], point.x), @max(box[3], point.y) };
    };
    out.ints(i16, &.{ @intCast(contours.len), box[0], box[1], box[2], box[3] });
    var end: i32 = -1;
    for (contours) |contour| {
        end += @intCast(contour.len);
        out.int(u16, @intCast(end));
    }
    out.int(u16, 0);
    for (contours) |contour| for (contour) |point| out.int(u8, @intFromBool(point.on));
    for ([_]bool{ true, false }) |x| {
        var previous: i16 = 0;
        for (contours) |contour| for (contour) |point| {
            const value = if (x) point.x else point.y;
            out.int(i16, value - previous);
            previous = value;
        };
    }
    return out.list.items;
}

/// A component of a composite glyph: `flags` and the bytes of its arguments and scales, as the flags say.
pub const Component = struct { glyph: u16, flags: u16, rest: []const u8 };

pub fn composite(arena: Allocator, components: []const Component) []const u8 {
    var out: Bytes = .{ .arena = arena };
    out.ints(i16, &.{ -1, 0, 0, 0, 0 });
    for (components) |component| {
        out.ints(u16, &.{ component.flags, component.glyph });
        out.raw(component.rest);
    }
    return out.list.items;
}

/// A segment of a `cmap` format 4: `glyphs`, when given, makes it read from the array.
pub const Segment = struct { start: u16, end: u16, delta: u16 = 0, glyphs: ?[]const u16 = null };

pub fn format4(arena: Allocator, segments: []const Segment) []const u8 {
    var out: Bytes = .{ .arena = arena };
    const twice: u16 = @intCast(2 * segments.len);
    out.ints(u16, &.{ 4, 0, 0, twice, 0, 0, 0 });
    for (segments) |segment| out.int(u16, segment.end);
    out.int(u16, 0);
    for (segments) |segment| out.int(u16, segment.start);
    for (segments) |segment| out.int(u16, segment.delta);
    var array: usize = 0;
    for (segments, 0..) |segment, n| {
        const glyphs = segment.glyphs orelse {
            out.int(u16, 0);
            continue;
        };
        out.int(u16, @intCast(2 * (segments.len - n + array)));
        array += glyphs.len;
    }
    for (segments) |segment| out.ints(u16, segment.glyphs orelse &.{});
    return out.list.items;
}

pub const Group = struct { start: u32, end: u32, glyph: u32 };

pub fn format12(arena: Allocator, groups: []const Group) []const u8 {
    var out: Bytes = .{ .arena = arena };
    out.ints(u16, &.{ 12, 0 });
    out.ints(u32, &.{ 0, 0, @intCast(groups.len) });
    for (groups) |group| out.ints(u32, &.{ group.start, group.end, group.glyph });
    return out.list.items;
}

pub const Encoding = struct { platform: u16, encoding: u16, subtable: []const u8 };

pub fn cmap(arena: Allocator, encodings: []const Encoding) []const u8 {
    var out: Bytes = .{ .arena = arena };
    out.ints(u16, &.{ 0, @intCast(encodings.len) });
    var offset: u32 = 4 + 8 * @as(u32, @intCast(encodings.len));
    for (encodings) |encoding| {
        out.ints(u16, &.{ encoding.platform, encoding.encoding });
        out.int(u32, offset);
        offset += @intCast(encoding.subtable.len);
    }
    for (encodings) |encoding| out.raw(encoding.subtable);
    return out.list.items;
}

/// The parts of a made-up font; each test changes the one it is about.
pub const Font = struct {
    version: u32 = 0x00010000,
    units_per_em: u16 = 1000,
    /// 0 short, 1 long.
    loca_format: i16 = 0,
    /// The `glyf` data of each glyph; glyph 0 is an empty `.notdef`.
    glyphs: []const []const u8 = &.{&.{}},
    /// All the glyphs when null.
    long_metrics: ?u16 = null,
    /// 'A' to glyph 1 when null.
    cmap: ?[]const u8 = null,
    kern: ?[]const u8 = null,
    /// In place of the `loca` the glyphs make.
    loca: ?[]const u8 = null,
    /// A table to leave out.
    without: ?*const [4]u8 = null,

    pub fn build(self: Font, arena: Allocator) []const u8 {
        const count: u16 = @intCast(self.glyphs.len);
        var glyf: Bytes = .{ .arena = arena };
        var loca: Bytes = .{ .arena = arena };
        for (self.glyphs) |glyph| {
            self.offset(&loca, glyf.list.items.len);
            glyf.raw(glyph);
            if (glyf.list.items.len % 2 == 1) glyf.int(u8, 0);
        }
        self.offset(&loca, glyf.list.items.len);
        const default_cmap = cmap(arena, &.{.{ .platform = 3, .encoding = 1, .subtable = format4(arena, &.{
            .{ .start = 'A', .end = 'A', .delta = 1 -% @as(u16, 'A') },
            .{ .start = 0xFFFF, .end = 0xFFFF, .delta = 1 },
        }) }});
        var tables: std.ArrayList(Table) = .empty;
        const all = [_]Table{
            .{ .tag = "head", .data = self.head(arena) },
            .{ .tag = "hhea", .data = self.hhea(arena, count) },
            .{ .tag = "maxp", .data = maxp(arena, count) },
            .{ .tag = "hmtx", .data = self.hmtx(arena, count) },
            .{ .tag = "cmap", .data = self.cmap orelse default_cmap },
            .{ .tag = "loca", .data = self.loca orelse loca.list.items },
            .{ .tag = "glyf", .data = glyf.list.items },
            .{ .tag = "kern", .data = self.kern orelse &.{} },
        };
        for (all) |table| {
            const left_out = if (self.without) |tag| std.mem.eql(u8, tag, table.tag) else false;
            const no_kern = self.kern == null and std.mem.eql(u8, table.tag, "kern");
            if (!left_out and !no_kern) tables.append(arena, table) catch @panic("out of memory");
        }
        return file(arena, self.version, tables.items);
    }

    fn offset(self: Font, loca: *Bytes, at: usize) void {
        if (self.loca_format == 1) loca.int(u32, @intCast(at)) else loca.int(u16, @intCast(at / 2));
    }

    fn head(self: Font, arena: Allocator) []const u8 {
        var out: Bytes = .{ .arena = arena };
        out.raw(&@as([18]u8, @splat(0)));
        out.int(u16, self.units_per_em);
        out.raw(&@as([30]u8, @splat(0)));
        out.int(i16, self.loca_format);
        out.int(i16, 0);
        return out.list.items;
    }

    fn hhea(self: Font, arena: Allocator, count: u16) []const u8 {
        var out: Bytes = .{ .arena = arena };
        out.ints(i16, &.{ 1, 0, 800, -200, 50 });
        out.raw(&@as([24]u8, @splat(0)));
        out.int(u16, self.long_metrics orelse count);
        return out.list.items;
    }

    /// Advance `500 + 10 n` and left bearing `n` for glyph `n`.
    fn hmtx(self: Font, arena: Allocator, count: u16) []const u8 {
        var out: Bytes = .{ .arena = arena };
        const long = self.long_metrics orelse count;
        for (0..count) |n| {
            if (n < long) out.int(u16, @intCast(500 + 10 * n));
            out.int(i16, @intCast(n));
        }
        return out.list.items;
    }
};

fn maxp(arena: Allocator, count: u16) []const u8 {
    var out: Bytes = .{ .arena = arena };
    out.int(u32, 0x00005000);
    out.int(u16, count);
    return out.list.items;
}
