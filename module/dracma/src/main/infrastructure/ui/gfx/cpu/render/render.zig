//! The functions of `gfx/cpu/render`; the types name the ones that are their methods.
const std = @import("std");

const commands = @import("infrastructure/ui/gfx/commands.zig");
const Rect = commands.Rect;
const types = @import("infrastructure/ui/gfx/cpu/render/types.zig");
const Axis = types.Axis;
const Covers = types.Covers;
const Sample = types.Sample;
const Sources = types.Sources;
const surfaces = @import("infrastructure/ui/gfx/cpu/surface.zig");
const Surface = surfaces.Surface;
const sources = @import("infrastructure/ui/gfx/sources.zig");

/// Nothing is written outside `dirty` and the surface, whatever the commands say.
pub fn render(surface: Surface, list: []const commands.Command, dirty: []const Rect, from: Sources) void {
    for (dirty) |rect| {
        const area = rect.intersect(surface.rect());
        surface.clear(area, from.background);
        draw(surface, list, area, from);
    }
}

fn draw(surface: Surface, list: []const commands.Command, area: Rect, from: Sources) void {
    var clips: [commands.max_depth + 1]Rect = undefined;
    clips[0] = area;
    var depth: usize = 0;
    const covers: Covers = .of(list, area);

    const shapes = @import("infrastructure/ui/gfx/cpu/shapes.zig");
    for (list, 0..) |command, index| {
        const clip = clips[depth];
        if (covers.hide(index, clip.intersect(boundsOf(command) orelse .empty))) continue;
        switch (command) {
            .push_clip => |rect| {
                const next = @min(depth + 1, commands.max_depth);
                clips[next] = clip.intersect(rect);
                depth = next;
            },
            .pop_clip => depth -|= 1,
            .fill => |value| shapes.fill(surface, clip.intersect(value.rect), value),
            .border => |value| shapes.border(surface, clip.intersect(value.rect), value),
            .line => |value| shapes.line(surface, clip, value),
            .glyph => |value| glyph(surface, clip.intersect(value.bounds), value, from.glyphs),
            .image => |value| image(surface, clip.intersect(value.dest), value, from.images),
        }
    }
}

/// The pixels a command may touch, its clip aside; null for a clip, which paints nothing.
fn boundsOf(command: commands.Command) ?Rect {
    return switch (command) {
        .push_clip, .pop_clip => null,
        .fill => |value| value.rect,
        .border => |value| value.rect,
        .line => |value| commands.lineBounds(value),
        .glyph => |value| value.bounds,
        .image => |value| value.dest,
    };
}

pub fn of(list: []const commands.Command, area: Rect) Covers {
    var result: Covers = .{};
    var clips: [commands.max_depth + 1]Rect = undefined;
    clips[0] = area;
    var depth: usize = 0;
    for (list, 0..) |command, index| {
        switch (command) {
            .push_clip => |rect| {
                const next = @min(depth + 1, commands.max_depth);
                clips[next] = clips[depth].intersect(rect);
                depth = next;
            },
            .pop_clip => depth -|= 1,
            .fill => |value| {
                if (value.color.a != 255 or value.radius != 0) continue;
                const rect = clips[depth].intersect(value.rect);
                if (rect.isEmpty() or rect.area() * 8 < area.area()) continue;
                result.items[result.count % result.items.len] = .{ .index = index, .rect = rect };
                result.count += 1;
            },
            else => {},
        }
    }
    return result;
}

/// Whether `rect`, painted by the command at `index`, is all under one drawn later.
pub fn hide(self: *const Covers, index: usize, rect: Rect) bool {
    if (rect.isEmpty()) return false;
    for (self.items) |cover| {
        if (cover.index > index and std.meta.eql(cover.rect.intersect(rect), rect)) return true;
    }
    return false;
}

fn glyph(surface: Surface, area: Rect, value: commands.Glyph, source: sources.GlyphSource) void {
    if (area.isEmpty()) return;
    const coverage = source.coverage(value.key) orelse return;
    const placed: Rect = .{
        .x = value.origin[0] + coverage.left,
        .y = value.origin[1] + coverage.top,
        .w = coverage.width,
        .h = coverage.height,
    };
    const inside = area.intersect(placed);
    for (0..@intCast(@max(inside.h, 0))) |dy| {
        const y = inside.y + @as(i32, @intCast(dy));
        const start = @as(usize, @intCast(y - placed.y)) * coverage.stride + @as(usize, @intCast(inside.x - placed.x));
        surface.blendSpan(inside.x, y, coverage.pixels[start..][0..@intCast(inside.w)], value.color);
    }
}

fn image(surface: Surface, area: Rect, value: commands.Image, source: sources.ImageSource) void {
    if (area.isEmpty()) return;
    const pixels = source.pixels(value.id) orelse return;
    if (pixels.width == 0 or pixels.height == 0) return;
    const columns: Axis = .of(value.dest.x, value.dest.w, pixels.width);
    const lines: Axis = .of(value.dest.y, value.dest.h, pixels.height);
    for (0..@intCast(area.h)) |dy| {
        const y = area.y + @as(i32, @intCast(dy));
        const from_y = lines.sample(y);
        for (0..@intCast(area.w)) |dx| {
            const x = area.x + @as(i32, @intCast(dx));
            surface.blendPixel(x, y, bilinear(pixels, columns.sample(x), from_y));
        }
    }
}

fn bilinear(pixels: sources.ImagePixels, x: Sample, y: Sample) surfaces.Premultiplied {
    const rows = [2][]const u32{ pixels.pixels[y.first * pixels.stride ..], pixels.pixels[y.second * pixels.stride ..] };
    var result: u32 = 0;
    inline for (0..4) |channel| {
        const shift: u5 = channel * 8;
        const top = lerp(rows[0][x.first] >> shift & 0xFF, rows[0][x.second] >> shift & 0xFF, x.weight);
        const below = lerp(rows[1][x.first] >> shift & 0xFF, rows[1][x.second] >> shift & 0xFF, x.weight);
        result |= ((lerp(top, below, y.weight) + 32768) >> 16 & 0xFF) << shift;
    }
    return result;
}

/// `a` to `b` by `weight` in 1/256: the result is 256 times finer than `a` and `b`.
fn lerp(a: u32, b: u32, weight: u32) u32 {
    return a * (256 - weight) + b * weight;
}
