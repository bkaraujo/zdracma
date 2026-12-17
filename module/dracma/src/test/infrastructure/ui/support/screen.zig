//! A UI with the embedded fonts and the light theme, fed with simulated events, frame after frame; a frame can be
//! drawn by the CPU backend and compared with its reference image.
const std = @import("std");
const gpa = std.testing.allocator;

const commands = @import("infrastructure/ui/gfx/commands.zig");
const surfaces = @import("infrastructure/ui/gfx/cpu/surface.zig");
const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const cache = @import("infrastructure/ui/gfx/glyphs.zig");
const inputs = @import("infrastructure/ui/toolkit/input.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");

pub const Screen = struct {
    font_list: [2]fonts.Font,
    ui: uis.Ui,
    arena: std.heap.ArenaAllocator,
    glyphs: cache.Glyphs,
    theme: themes.Theme = themes.light,
    area: commands.Rect,
    last: []const commands.Command = &.{},

    /// In place: the UI and the glyph cache point to the fonts.
    pub fn init(self: *Screen, width: i32, height: i32) !void {
        const embedded = @import("infrastructure/ui/gfx/font/embedded.zig");
        self.* = .{
            .font_list = .{ try .parse(embedded.regular), try .parse(embedded.bold) },
            .ui = undefined,
            .arena = .init(gpa),
            .glyphs = undefined,
            .area = .{ .x = 0, .y = 0, .w = width, .h = height },
        };
        self.ui = .init(gpa, &self.font_list);
        self.glyphs = try .init(gpa, &self.font_list, 512, 512);
    }

    pub fn deinit(self: *Screen) void {
        self.glyphs.deinit();
        self.ui.deinit();
        self.arena.deinit();
    }

    pub fn begin(self: *Screen) !void {
        _ = self.arena.reset(.retain_capacity);
        try self.ui.begin(self.arena.allocator(), self.area, 120);
    }

    pub fn end(self: *Screen) ![]const commands.Command {
        var list: commands.List = .empty;
        try self.ui.end(&list);
        self.last = try list.finish();
        return self.last;
    }

    pub fn feed(self: *Screen, event: inputs.Event) !void {
        try self.ui.feed(event);
    }

    pub fn move(self: *Screen, point: [2]i32) !void {
        try self.feed(.{ .pointer = point });
    }

    pub fn press(self: *Screen, point: [2]i32) !void {
        try self.feed(.{ .button = .{ .pressed = true, .at = point } });
    }

    pub fn release(self: *Screen, point: [2]i32) !void {
        try self.feed(.{ .button = .{ .pressed = false, .at = point } });
    }

    pub fn key(self: *Screen, which: inputs.Key, modifiers: inputs.Modifiers) !void {
        try self.feed(.{ .key = .{ .key = which, .modifiers = modifiers } });
    }

    /// A shortcut such as Control+C.
    pub fn shortcut(self: *Screen, codepoint: u21) !void {
        try self.feed(.{ .key = .{ .key = .character, .codepoint = codepoint, .modifiers = .{ .control = true } } });
    }

    pub fn rect(self: *const Screen, id: uis.Id) commands.Rect {
        return self.ui.rectOf(id) orelse .empty;
    }

    /// Somewhere inside the part, `x` pixels from its left.
    pub fn at(self: *const Screen, id: uis.Id, x: i32) [2]i32 {
        const where = self.rect(id);
        return .{ where.x + x, where.y + @divFloor(where.h, 2) };
    }

    /// The last frame drawn on `surface`, against `src/test/infrastructure/ui/reference/<name>.pam`.
    pub fn check(self: *Screen, comptime name: []const u8, surface: surfaces.Surface) !void {
        self.glyphs.beginFrame();
        const white: commands.Color = .{ .r = 255, .g = 255, .b = 255, .a = 255 };

        const cpu = @import("infrastructure/ui/gfx/cpu/render.zig");

        const pictures = @import("infrastructure/ui/gfx/images.zig");
        cpu.render(surface, self.last, &.{surface.rect()}, .{ .glyphs = self.glyphs.source(), .images = pictures.source(), .background = white });

        const reference = @import("reference.zig");
        try reference.check(name, surface);
    }
};
