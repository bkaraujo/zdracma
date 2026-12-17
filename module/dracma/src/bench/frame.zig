//! `zig build bench`: the time of a whole 1920 × 1080 frame of about 2,000 commands in the CPU backend, always built
//! in ReleaseSafe. Out of the tests and the CI: the target is under 16 ms on the development machine.
const std = @import("std");

const gfx = @import("infrastructure/ui/gfx/commands.zig");
const sources = @import("infrastructure/ui/gfx/sources.zig");

const width = 1920;
const height = 1080;
const frames = 30;

/// Glyphs of 8 × 12 with a soft edge, as a font of 16 px gives.
const Glyphs = struct {
    coverage: [8 * 12]u8,

    fn init() Glyphs {
        var result: Glyphs = .{ .coverage = undefined };
        for (&result.coverage, 0..) |*value, index| value.* = if (index % 8 == 0 or index % 8 == 7) 90 else 255;
        return result;
    }

    fn get(context: *anyopaque, _: gfx.GlyphKey) ?sources.Coverage {
        const self: *Glyphs = @ptrCast(@alignCast(context));
        return .{ .pixels = &self.coverage, .width = 8, .height = 12, .stride = 8, .left = 0, .top = -12 };
    }
};

fn noImage(_: *anyopaque, _: gfx.ImageId) ?sources.ImagePixels {
    return null;
}

/// A table of 40 rows: a band, a rounded button with a border, a separator and 40 glyphs each.
fn scene(arena: std.mem.Allocator) ![]const gfx.Command {
    var list: gfx.List = .empty;
    const ink: gfx.Color = .{ .r = 30, .g = 30, .b = 40, .a = 255 };
    for (0..40) |row| {
        const y: i32 = @intCast(row * 27);
        const shade: u8 = if (row % 2 == 0) 245 else 235;
        try list.fill(arena, .{ .rect = .{ .x = 0, .y = y, .w = width, .h = 27 }, .color = .{ .r = shade, .g = shade, .b = shade, .a = 255 } });
        try list.fill(arena, .{ .rect = .{ .x = 1700, .y = y + 3, .w = 180, .h = 21 }, .radius = 6, .color = .{ .r = 60, .g = 120, .b = 220, .a = 230 } });
        try list.border(arena, .{ .rect = .{ .x = 1700, .y = y + 3, .w = 180, .h = 21 }, .radius = 6, .width = 1, .color = ink });
        const line_y = (y + 26) * 64 + 32;
        try list.line(arena, .{ .from = .{ .x = 0, .y = line_y }, .to = .{ .x = width * 64, .y = line_y }, .width = 64, .color = ink });
        for (0..40) |column| {
            const x: i32 = @intCast(20 + column * 40);
            const key: gfx.GlyphKey = .{ .font = @enumFromInt(0), .glyph = @intCast(column), .size = 16 * 64, .scale = 120, .subpixel = 0 };
            try list.glyph(arena, .{ .key = key, .origin = .{ x, y + 20 }, .bounds = .{ .x = x, .y = y + 8, .w = 8, .h = 12 }, .color = ink });
        }
    }
    return list.finish();
}

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const io = init.io;
    const pixels = try gpa.alloc(u32, width * height);
    defer gpa.free(pixels);
    const commands = try scene(init.arena.allocator());
    var glyphs: Glyphs = .init();

    const cpu = @import("infrastructure/ui/gfx/cpu/render.zig");
    const from: cpu.Sources = .{
        .glyphs = .{ .context = &glyphs, .coverageFn = Glyphs.get },
        .images = .{ .context = &glyphs, .pixelsFn = noImage },
        .background = .{ .r = 255, .g = 255, .b = 255, .a = 255 },
    };

    const surfaces = @import("infrastructure/ui/gfx/cpu/surface.zig");
    const surface: surfaces.Surface = .{ .pixels = pixels, .width = width, .height = height, .stride = width };
    var best: i96 = std.math.maxInt(i96);
    for (0..frames) |_| {
        const start = std.Io.Clock.awake.now(io);
        cpu.render(surface, commands, &.{surface.rect()}, from);
        best = @min(best, start.durationTo(std.Io.Clock.awake.now(io)).nanoseconds);
    }
    std.debug.print("{d} commands, 1920 x 1080: best of {d} frames {d:.2} ms\n", .{ commands.len, frames, @as(f64, @floatFromInt(best)) / 1e6 });
}
