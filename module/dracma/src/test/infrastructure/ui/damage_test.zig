const std = @import("std");
const equal = std.testing.expectEqual;
const equalSlices = std.testing.expectEqualSlices;

const gfx = @import("infrastructure/ui/gfx/commands.zig");
const Rect = gfx.Rect;
const Color = gfx.Color;
const damage = @import("infrastructure/ui/gfx/damage.zig");
const fake = @import("support/fake.zig");

const screen: Rect = .{ .x = 0, .y = 0, .w = 96, .h = 64 };
const white: Color = .{ .r = 255, .g = 255, .b = 255, .a = 255 };
const ink: Color = .{ .r = 20, .g = 40, .b = 120, .a = 255 };
const blue: Color = .{ .r = 60, .g = 120, .b = 220, .a = 255 };
const red: Color = .{ .r = 220, .g = 40, .b = 40, .a = 255 };

fn rect(x: i32, y: i32, w: i32, h: i32) Rect {
    return .{ .x = x, .y = y, .w = w, .h = h };
}

/// A button: background, border and as many glyphs as the label has.
const Button = struct { at: Rect, color: Color = blue, label: u8 = 3 };

/// A background, three buttons in a row, a separator, an image, and a clipped panel.
const Screen = struct {
    buttons: [3]Button = .{ .{ .at = rect(4, 4, 24, 14) }, .{ .at = rect(36, 4, 24, 14) }, .{ .at = rect(68, 4, 24, 14) } },
    line_y: i32 = 24,
    image: u32 = 0,
    panel: Rect = rect(4, 30, 40, 30),
    panel_color: Color = red,

    fn list(self: Screen, scratch: std.mem.Allocator) ![]const gfx.Command {
        var result: gfx.List = .empty;
        try result.fill(scratch, .{ .rect = screen, .color = white });
        for (self.buttons) |button| try addButton(&result, scratch, button);
        const y = self.line_y * 64 + 32;
        try result.line(scratch, .{ .from = .{ .x = 0, .y = y }, .to = .{ .x = 96 * 64, .y = y }, .width = 64, .color = ink });
        try result.image(scratch, .{ .id = @enumFromInt(1), .generation = self.image, .dest = rect(60, 36, 16, 16) });
        try result.pushClip(scratch, self.panel);
        try result.fill(scratch, .{ .rect = rect(0, 30, 50, 34), .radius = 4, .color = self.panel_color });
        try result.popClip(scratch);
        return result.finish();
    }
};

fn addButton(list: *gfx.List, scratch: std.mem.Allocator, button: Button) !void {
    try list.fill(scratch, .{ .rect = button.at, .radius = 3, .color = button.color });
    try list.border(scratch, .{ .rect = button.at, .radius = 3, .width = 1, .color = ink });
    for (0..button.label) |n| {
        const x = button.at.x + 3 + @as(i32, @intCast(n)) * 6;
        const key: gfx.GlyphKey = .{ .font = @enumFromInt(0), .glyph = @intCast(n + 1), .size = 64 * 10, .scale = 120, .subpixel = 0 };
        try list.glyph(scratch, .{ .key = key, .origin = .{ x, button.at.y + 12 }, .bounds = rect(x, button.at.y + 3, 6, 9), .color = ink });
    }
}

const Frames = struct {
    arena: std.heap.ArenaAllocator = .init(std.testing.allocator),
    rects: std.ArrayList(Rect) = .empty,

    fn deinit(self: *Frames) void {
        self.arena.deinit();
    }

    fn diff(self: *Frames, a: Screen, b: Screen) ![]const Rect {
        const scratch = self.arena.allocator();
        self.rects = .empty;
        try damage.diff(scratch, try a.list(scratch), try b.list(scratch), screen, .{}, &self.rects);
        return self.rects.items;
    }
};

test "the first frame dirties the whole surface; the same list, nothing" {
    var frames: Frames = .{};
    defer frames.deinit();
    const scratch = frames.arena.allocator();
    try damage.diff(scratch, &.{}, try (Screen{}).list(scratch), screen, .{}, &frames.rects);
    try equalSlices(Rect, &.{screen}, frames.rects.items);
    try equal(@as(usize, 0), (try frames.diff(.{}, .{})).len);
}

test "changing a button dirties only its area" {
    var frames: Frames = .{};
    defer frames.deinit();
    var b: Screen = .{};
    b.buttons[1].color = red;
    try equalSlices(Rect, &.{rect(36, 4, 24, 14)}, try frames.diff(.{}, b));
    b = .{};
    b.buttons[1].label = 1;
    try equalSlices(Rect, &.{rect(45, 7, 12, 9)}, try frames.diff(.{}, b));
}

test "two buttons far apart are two rectangles; close, one" {
    var frames: Frames = .{};
    defer frames.deinit();
    var b: Screen = .{};
    b.buttons[0].color = red;
    b.buttons[2].color = red;
    try equal(@as(usize, 2), (try frames.diff(.{}, b)).len);
    b = .{};
    b.buttons[0].color = red;
    b.buttons[1].color = red;
    try equalSlices(Rect, &.{rect(4, 4, 56, 14)}, try frames.diff(.{}, b));
}

test "a command that moves dirties where it was and where it is" {
    var frames: Frames = .{};
    defer frames.deinit();
    var b: Screen = .{};
    b.line_y = 40;
    try equalSlices(Rect, &.{ rect(0, 39, 96, 3), rect(0, 23, 96, 3) }, try frames.diff(.{}, b));
}

test "a clip that changes dirties what is inside it; a new generation, the image" {
    var frames: Frames = .{};
    defer frames.deinit();
    var b: Screen = .{};
    b.panel = rect(4, 30, 20, 30);
    try equalSlices(Rect, &.{rect(4, 30, 40, 30)}, try frames.diff(.{}, b));
    b = .{};
    b.image = 1;
    try equalSlices(Rect, &.{rect(60, 36, 16, 16)}, try frames.diff(.{}, b));
    b = .{};
    b.panel = rect(100, 0, 4, 4);
    b.panel_color = blue;
    try equalSlices(Rect, &.{rect(4, 30, 40, 30)}, try frames.diff(.{}, b));
}

test "two unchanged commands that swap places dirty one of them, whether they overlap or not" {
    const scratch = std.testing.allocator;
    var arena: std.heap.ArenaAllocator = .init(scratch);
    defer arena.deinit();
    const a = arena.allocator();
    const one: gfx.Command = .{ .fill = .{ .rect = rect(0, 0, 10, 10), .color = red } };
    const two: gfx.Command = .{ .fill = .{ .rect = rect(5, 5, 10, 10), .color = blue } };
    const far: gfx.Command = .{ .fill = .{ .rect = rect(80, 50, 10, 10), .color = blue } };
    var out: std.ArrayList(Rect) = .empty;
    try damage.diff(a, &.{ one, two }, &.{ two, one }, screen, .{}, &out);
    try equalSlices(Rect, &.{rect(0, 0, 10, 10)}, out.items);
    out = .empty;
    try damage.diff(a, &.{ one, far, one }, &.{ far, one, one }, screen, .{}, &out);
    try equalSlices(Rect, &.{rect(0, 0, 10, 10)}, out.items);
}

test "identical commands are paired in order" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const same: gfx.Command = .{ .fill = .{ .rect = rect(20, 20, 10, 10), .color = red } };
    const first: gfx.Command = .{ .fill = .{ .rect = rect(0, 0, 4, 4), .color = red } };
    const last: gfx.Command = .{ .fill = .{ .rect = rect(90, 60, 4, 4), .color = red } };
    const other: gfx.Command = .{ .fill = .{ .rect = rect(90, 60, 4, 4), .color = blue } };
    var out: std.ArrayList(Rect) = .empty;
    try damage.diff(a, &.{ first, same, same, last }, &.{ same, same, other }, screen, .{}, &out);
    try equalSlices(Rect, &.{ rect(0, 0, 4, 4), rect(90, 60, 4, 4) }, out.items);
}

test "more changes than max_rects are one rectangle" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var before: [4]gfx.Command = undefined;
    var after: [4]gfx.Command = undefined;
    for (&before, &after, 0..) |*old, *new, n| {
        const at = rect(@intCast(n * 30), @intCast(n * 20), 4, 4);
        old.* = .{ .fill = .{ .rect = at, .color = red } };
        new.* = .{ .fill = .{ .rect = at, .color = blue } };
    }
    var out: std.ArrayList(Rect) = .empty;
    try damage.diff(a, &before, &after, screen, .{ .max_rects = 3 }, &out);
    try equalSlices(Rect, &.{rect(0, 0, 94, 64)}, out.items);
}

test "out of memory" {
    var frames: Frames = .{};
    defer frames.deinit();
    const scratch = frames.arena.allocator();
    const a = try (Screen{}).list(scratch);
    var b: Screen = .{};
    b.buttons[1].color = red;
    const list_b = try b.list(scratch);
    var out: std.ArrayList(Rect) = .empty;
    var fails: usize = 0;
    for (0..32) |n| {
        var failing: std.testing.FailingAllocator = .init(scratch, .{ .fail_index = n });
        out = .empty;
        damage.diff(failing.allocator(), a, list_b, screen, .{}, &out) catch {
            fails += 1;
            continue;
        };
    }
    try std.testing.expect(fails > 3);
}

fn render(surface: @import("infrastructure/ui/gfx/cpu/surface.zig").Surface, list: []const gfx.Command, dirty: []const Rect) void {
    var glyphs: fake.Glyphs = .{};
    var images: fake.Images = .{};

    const cpu = @import("infrastructure/ui/gfx/cpu/render.zig");
    cpu.render(surface, list, dirty, .{ .glyphs = glyphs.source(), .images = images.source(), .background = white });
}

test "drawing only the damage gives the same frame as drawing it whole" {
    var frames: Frames = .{};
    defer frames.deinit();
    const scratch = frames.arena.allocator();
    var changes: [10]Screen = @splat(.{});
    changes[0].buttons[0].color = red;
    changes[1].buttons[2].label = 0;
    changes[2].line_y = 50;
    changes[3].panel = rect(10, 40, 50, 10);
    changes[4].image = 3;
    changes[5].buttons[1].at = rect(40, 8, 24, 14);
    changes[6].panel_color = ink;
    changes[7].buttons = .{ .{ .at = rect(0, 0, 8, 8) }, .{ .at = rect(70, 40, 20, 20) }, .{ .at = rect(30, 30, 9, 9) } };
    changes[8].line_y = 0;
    changes[9].buttons[0].label = 4;

    const reference = @import("support/reference.zig");
    for (changes) |b| {
        const before = try (Screen{}).list(scratch);
        const after = try b.list(scratch);
        var whole: fake.Canvas(96, 64, 96) = .{};
        render(whole.surface(), after, &.{screen});
        var partial: fake.Canvas(96, 64, 96) = .{};
        render(partial.surface(), before, &.{screen});
        var out: std.ArrayList(Rect) = .empty;
        try damage.diff(scratch, before, after, screen, .{}, &out);
        render(partial.surface(), after, out.items);
        try equal(reference.hash(&whole.pixels), reference.hash(&partial.pixels));
    }
}
