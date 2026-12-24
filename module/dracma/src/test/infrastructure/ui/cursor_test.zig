const std = @import("std");
const equal = std.testing.expectEqual;
const equalSlices = std.testing.expectEqualSlices;

const cursors = @import("infrastructure/ui/platform/linux/cursor.zig");
const Shape = cursors.Shape;
const compositor = @import("support/compositor.zig");
const id = compositor.id;
const fixtures = @import("support/fixture.zig");
const Fixture = fixtures.Fixture;
const fixed = fixtures.fixed;
const motion = fixtures.motion;

/// The ids the client makes after the pointer and the keyboard.
const next = id.keyboard + 1;

fn enter(f: *Fixture, serial: u32, x: i32, y: i32) !void {
    try f.server.say(&f.session, id.pointer, 0, .{ serial, @as(u32, id.surface), fixed(x), fixed(y) });
}

fn leave(f: *Fixture) !void {
    try f.server.say(&f.session, id.pointer, 1, .{ @as(u32, 8), @as(u32, id.surface) });
}

/// The words of the body of the only request, which must be `(object, opcode)`.
fn only(f: *Fixture, object: u32, opcode: u16) ![]const u32 {
    const sent = try f.requests();
    try equal(@as(usize, 1), sent.len);
    try equal(object, sent[0].object);
    try equal(opcode, sent[0].opcode);
    const words = try f.arena.allocator().alloc(u32, sent[0].body.len / 4);
    for (words, 0..) |*value, index| value.* = std.mem.readInt(u32, sent[0].body[index * 4 ..][0..4], .little);
    return words;
}

test "each border and corner has its double arrow; the rest of the window has the arrow" {
    const decoration = @import("infrastructure/ui/platform/linux/decoration.zig");
    const parts = [_]decoration.Part{ .top, .bottom, .left, .right, .top_left, .top_right, .bottom_left, .bottom_right, .title, .content };
    const shapes = [_]Shape{ .n_resize, .s_resize, .w_resize, .e_resize, .nw_resize, .ne_resize, .sw_resize, .se_resize, .default, .default };
    for (parts, shapes) |part, shape| try equal(shape, cursors.of(part));
}

test "with the compositor's shapes, the shape follows the part under the pointer from its entering to its leaving" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.session.start();
    try f.server.announceAll(&f.session);
    try f.server.announce(&f.session, 10, "wp_cursor_shape_manager_v1");
    try f.server.say(&f.session, id.callback, 0, .{@as(u32, 0)});
    _ = try f.requests();
    try f.configure(400, 300, &.{4});
    try f.server.say(&f.session, id.seat, 0, .{@as(u32, 1)});
    try f.expectPairs(&.{ .{ id.xdg_surface, 4 }, .{ id.seat, 0 }, .{ id.registry, 0 }, .{ id.pointer + 1, 1 } });
    const device = id.pointer + 2;
    try enter(&f, 7, 100, 2);
    try equalSlices(u32, &.{ 7, @intFromEnum(Shape.n_resize) }, try only(&f, device, 1));
    try motion(&f, 101, 3);
    try equal(@as(usize, 0), (try f.requests()).len);
    try motion(&f, 100, 100);
    try equalSlices(u32, &.{ 7, @intFromEnum(Shape.default) }, try only(&f, device, 1));
    try motion(&f, 2, 100);
    try equalSlices(u32, &.{ 7, @intFromEnum(Shape.w_resize) }, try only(&f, device, 1));
    try leave(&f);
    try motion(&f, 100, 2);
    try equal(@as(usize, 0), (try f.requests()).len);
    // Taken off and put back: a new pointer has a shape of its own, by the same manager.
    try f.server.say(&f.session, id.seat, 0, .{@as(u32, 0)});
    try f.expectPairs(&.{ .{ id.pointer, 1 }, .{ device, 0 } });
    try f.server.say(&f.session, id.seat, 0, .{@as(u32, 1)});
    try f.expectPairs(&.{ .{ id.seat, 0 }, .{ id.pointer + 1, 1 } });
}

/// A theme of square images of one color, `side` pixels a side, with none of `missing`.
const Theme = struct {
    side: u32 = 4,
    missing: ?Shape = null,
    asked: u32 = 0,
    pixels: [16]u32 = @splat(0xff102030),

    fn source(self: *Theme) cursors.Source {
        return .{ .context = self, .loadFn = load };
    }

    fn load(context: *anyopaque, shape: Shape, size: u32) ?cursors.Image {
        const self: *Theme = @ptrCast(@alignCast(context));
        self.asked = size;
        if (shape == self.missing) return null;
        return .{ .width = self.side, .height = self.side, .hot = .{ 2, 3 }, .pixels = self.pixels[0 .. self.side * self.side] };
    }
};

const surface = struct {
    const attach = 1;
    const commit = 6;
    const scale = 8;
    const damage = 9;
};

test "with no shapes from the compositor, each shape is made once from the theme and set on a surface of its own" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    var theme: Theme = .{ .missing = .w_resize };
    f.session.system.cursors = theme.source();
    try fixtures.withPointer(&f);
    const pool = next;
    const top = next + 1;
    const own = next + 2;
    try enter(&f, 7, 100, 2);
    try f.expectPairs(&.{
        .{ id.shm, 0 },          .{ pool, 0 },             .{ pool, 1 },             .{ id.compositor, 0 }, .{ own, surface.attach },
        .{ own, surface.scale }, .{ own, surface.damage }, .{ own, surface.commit }, .{ id.pointer, 0 },
    });
    try equal(@as(u32, 24), theme.asked);
    try equal(@as(u32, 1), f.memory.created);
    try motion(&f, 100, 100);
    try f.expectPairs(&.{
        .{ id.shm, 0 },           .{ own + 1, 0 },          .{ own + 1, 1 },    .{ own, surface.attach }, .{ own, surface.scale },
        .{ own, surface.damage }, .{ own, surface.commit }, .{ id.pointer, 0 },
    });
    try motion(&f, 100, 2);
    const sent = try f.requests();
    try equal(@as(usize, 5), sent.len);
    try equal(@as(u32, top), std.mem.readInt(u32, sent[0].body[0..4], .little));
    try equalSlices(u8, std.mem.asBytes(&[_]u32{ 7, own, 2, 3 }), sent[4].body);
    try motion(&f, 2, 100);
    try equal(@as(usize, 0), (try f.requests()).len);
}

test "on a doubled screen the theme's image is asked twice as big, and shown at 1 when it does not divide" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    var theme: Theme = .{};
    f.session.system.cursors = theme.source();
    try fixtures.withPointer(&f);
    try f.server.say(&f.session, id.scale, 0, .{@as(u32, 240)});
    _ = try f.requests();
    try enter(&f, 7, 100, 2);
    try equal(@as(u32, 48), theme.asked);
    var sent = try f.requests();
    try equalSlices(u8, std.mem.asBytes(&[_]i32{2}), sent[5].body);
    try equalSlices(u8, std.mem.asBytes(&[_]u32{ 7, next + 2, 1, 1 }), sent[8].body);
    theme.side = 3;
    try motion(&f, 100, 100);
    sent = try f.requests();
    try equalSlices(u8, std.mem.asBytes(&[_]i32{1}), sent[4].body);
    try equalSlices(u8, std.mem.asBytes(&[_]u32{ 7, next + 2, 2, 3 }), sent[7].body);
}

test "with no theme, or no memory for the image, the pointer keeps the compositor's" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try fixtures.withPointer(&f);
    try enter(&f, 7, 100, 2);
    try equal(@as(usize, 0), (try f.requests()).len);
    var theme: Theme = .{};
    f.session.system.cursors = theme.source();
    f.memory.fail = true;
    try std.testing.expectError(error.ShmFailed, motion(&f, 100, 100));
}
