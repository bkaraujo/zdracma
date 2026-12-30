//! Loads a glyph hinted, as FreeType does: a simple glyph scaled to 26.6 with its four phantom points, then its
//! instructions; a composite glyph from its components, each hinted, transformed and moved, then its own
//! instructions on all their points.
const std = @import("std");
const Allocator = std.mem.Allocator;

const bytes = @import("infrastructure/ui/gfx/font/bytes.zig");
const glyf = @import("infrastructure/ui/gfx/font/glyf.zig");
const fixed = @import("infrastructure/ui/gfx/font/hint/fixed.zig");
const hinters = @import("infrastructure/ui/gfx/font/hint/hinter.zig");
const Hinter = hinters.Hinter;
const machine = @import("infrastructure/ui/gfx/font/hint/interpreter.zig");
const state = @import("infrastructure/ui/gfx/font/hint/state.zig");
const outlines = @import("infrastructure/ui/gfx/font/outline.zig");

/// What reading a glyph fails with, or running its instructions.
pub const Error = glyf.Error || machine.Error;

/// The glyph so far, its points hinted in 26.6, and the memory of the zone being hinted.
pub const Work = struct {
    points: std.ArrayList([2]i32) = .empty,
    /// The on-curve flag of each point, which instructions may change.
    flags: std.ArrayList(u8) = .empty,
    ends: std.ArrayList(u16) = .empty,
    zone: state.Points = .{},
    /// The ends of the zone's contours, from its first point.
    zone_ends: std.ArrayList(u16) = .empty,
    /// A simple glyph as `glyf` reads it.
    outline: outlines.Outline = .{},
    /// Backward compatibility, which a glyph may end with `INSTCTRL` for itself and the components after.
    backward: bool = true,

    pub fn deinit(self: *Work, gpa: Allocator) void {
        self.points.deinit(gpa);
        self.flags.deinit(gpa);
        self.ends.deinit(gpa);
        self.zone.deinit(gpa);
        self.zone_ends.deinit(gpa);
        self.outline.deinit(gpa);
    }

    /// The glyph in pixels.
    pub fn write(self: *const Work, gpa: Allocator, out: *outlines.Outline) Allocator.Error!void {
        out.clear();
        try out.points.ensureTotalCapacity(gpa, self.points.items.len);
        try out.contour_ends.ensureTotalCapacity(gpa, self.ends.items.len);
        for (self.points.items, self.flags.items) |point, flag| {
            const x: f32 = @floatFromInt(point[0]);
            const y: f32 = @floatFromInt(point[1]);
            out.points.appendAssumeCapacity(.{ .x = x / 64, .y = y / 64, .on = flag & state.on_curve != 0 });
        }
        for (self.ends.items) |end| out.contour_ends.appendAssumeCapacity(end);
    }
};

/// Hints `index` into `h.work`, at the size `h` is prepared for.
pub fn glyph(h: *Hinter, gpa: Allocator, index: u16) Error!void {
    const work = &h.work;
    work.points.clearRetainingCapacity();
    work.flags.clearRetainingCapacity();
    work.ends.clearRetainingCapacity();
    work.backward = h.gs.instruct_control & 4 == 0;
    try load(h, gpa, index, 0);
}

fn load(h: *Hinter, gpa: Allocator, index: u16, depth: u8) Error!void {
    if (depth > glyf.max_depth) return error.InvalidFont;
    const data = try h.font.glyphs.data(index);
    if (data.len == 0) return;
    const contours = try bytes.int(i16, data, 0);
    if (contours >= 0) return simple(h, gpa, .{ .index = index, .data = data }, @intCast(contours));
    return composite(h, gpa, .{ .index = index, .data = data }, depth);
}

/// A glyph of the font and its bytes in `glyf`.
const Glyph = struct { index: u16, data: []const u8 };

/// Scaled, then hinted by its instructions.
fn simple(h: *Hinter, gpa: Allocator, g: Glyph, contours: u16) Error!void {
    const work = &h.work;
    work.outline.clear();
    try glyf.simple(gpa, g.data, contours, &work.outline);
    const points = work.outline.points.items;
    try work.zone.reset(gpa, points.len + 4);
    const zone = &work.zone;
    for (points, zone.orus.items[0..points.len], zone.flags.items[0..points.len]) |point, *orus, *flag| {
        orus.* = .{ @intFromFloat(point.x), @intFromFloat(point.y) };
        flag.* = if (point.on) state.on_curve else 0;
    }
    @memcpy(zone.orus.items[points.len..], &try phantoms(h, g));
    const scale = h.scale();
    for (zone.cur.items, zone.orus.items) |*cur, orus| cur.* = .{ fixed.mulFix(orus[0], scale), fixed.mulFix(orus[1], scale) };
    work.zone_ends.clearRetainingCapacity();
    for (work.outline.contour_ends.items) |end| try work.zone_ends.append(gpa, @intCast(end));
    const code = try glyf.instructions(g.data, contours);
    if (code.len > 0) try run(h, code, .{ .composite = false, .point_scale = scale });
    try keep(h, gpa, points.len);
}

/// The phantom points in font units: the left side and the advance on the baseline, then the top and the bottom of
/// the vertical advance, at the middle of the advance.
fn phantoms(h: *const Hinter, g: Glyph) Error![4][2]i32 {
    const metrics = try h.font.metrics(g.index);
    const left = @as(i32, try bytes.int(i16, g.data, 2)) - metrics.left_bearing;
    const advance: i32 = metrics.advance;
    const middle = @divTrunc(advance, 2);
    const top: i32 = h.tables.ascender;
    return .{ .{ left, 0 }, .{ left + advance, 0 }, .{ middle, top }, .{ middle, top - h.tables.vertical_advance } };
}

/// What changes in a run between a simple glyph and a composite one; `point_scale` as in `machine.Metrics`.
const Run = struct { composite: bool, point_scale: i32 };

/// The glyph's instructions on the zone, the original points where they are now and the phantom points rounded.
fn run(h: *Hinter, code: []const u8, how: Run) machine.Error!void {
    const zone = &h.work.zone;
    @memcpy(zone.org.items, zone.cur.items);
    const cur = zone.cur.items;
    const n = cur.len;
    cur[n - 4][0] = fixed.round(cur[n - 4][0]);
    cur[n - 3][0] = fixed.round(cur[n - 3][0]);
    cur[n - 2][1] = fixed.round(cur[n - 2][1]);
    cur[n - 1][1] = fixed.round(cur[n - 1][1]);
    var ex = h.exec(1, zone.zone(h.work.zone_ends.items));
    ex.program.codes[2] = code;
    ex.gs = h.gs;
    ex.gs.round = .grid;
    ex.metrics.point_scale = how.point_scale;
    ex.mode = .{ .composite = how.composite, .backward = h.work.backward };
    try ex.run(.glyph);
    h.work.backward = ex.mode.backward;
}

/// Adds the zone's first `n` points and its contours to the glyph.
fn keep(h: *Hinter, gpa: Allocator, n: usize) Error!void {
    const work = &h.work;
    const first = work.points.items.len;
    if (first + n > glyf.max_points) return error.InvalidFont;
    try work.points.appendSlice(gpa, work.zone.cur.items[0..n]);
    try work.flags.appendSlice(gpa, work.zone.flags.items[0..n]);
    for (work.zone_ends.items) |end| try work.ends.append(gpa, @intCast(first + end));
}

/// Its components, each hinted then placed; then, if it has some, its instructions on all their points.
fn composite(h: *Hinter, gpa: Allocator, g: Glyph, depth: u8) Error!void {
    const work = &h.work;
    const first = work.points.items.len;
    const first_contour = work.ends.items.len;
    var components: glyf.Components = .{ .data = g.data };
    while (try components.next()) |component| {
        if (component.flags & glyf.xy_values == 0) return error.UnsupportedFont;
        const start = work.points.items.len;
        try load(h, gpa, component.glyph, depth + 1);
        try place(work.points.items[start..], component, h.scale());
    }
    const code = try components.instructions();
    if (code.len == 0) return;
    const n = work.points.items.len - first;
    try work.zone.reset(gpa, n + 4);
    @memcpy(work.zone.cur.items[0..n], work.points.items[first..]);
    for (work.zone.flags.items[0..n], work.flags.items[first..]) |*flag, kept| flag.* = kept & state.on_curve;
    const scale = h.scale();
    for (work.zone.cur.items[n..], try phantoms(h, g)) |*cur, orus| cur.* = .{ fixed.mulFix(orus[0], scale), fixed.mulFix(orus[1], scale) };
    @memcpy(work.zone.orus.items, work.zone.cur.items);
    work.zone_ends.clearRetainingCapacity();
    for (work.ends.items[first_contour..]) |end| try work.zone_ends.append(gpa, @intCast(end - first));
    try run(h, code, .{ .composite = true, .point_scale = 0x10000 });
    @memcpy(work.points.items[first..], work.zone.cur.items[0..n]);
    @memcpy(work.flags.items[first..], work.zone.flags.items[0..n]);
}

/// A component's points transformed by its matrix, then moved by its offset, scaled; rounded in y when it asks. An
/// offset scaled by the matrix is not supported.
fn place(points: [][2]i32, component: glyf.Component, scale: i32) Error!void {
    const scaled = component.flags & (glyf.one_scale | glyf.two_scales | glyf.matrix) != 0;
    if (scaled) {
        const m = component.matrix;
        for (points) |*point| {
            const x = point[0];
            const y = point[1];
            point.* = .{
                fixed.mulFix(x, @as(i32, m[0]) << 2) +% fixed.mulFix(y, @as(i32, m[2]) << 2),
                fixed.mulFix(x, @as(i32, m[1]) << 2) +% fixed.mulFix(y, @as(i32, m[3]) << 2),
            };
        }
    }
    const arguments = component.arguments;
    if (arguments[0] == 0 and arguments[1] == 0) return;
    if (scaled and component.flags & glyf.scaled_offset != 0) return error.UnsupportedFont;
    const x = fixed.mulFix(arguments[0], scale);
    var y = fixed.mulFix(arguments[1], scale);
    if (component.flags & glyf.round_xy != 0) y = fixed.round(y);
    for (points) |*point| point.* = .{ point[0] +% x, point[1] +% y };
}
