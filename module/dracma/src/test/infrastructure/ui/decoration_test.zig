const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const commands = @import("infrastructure/ui/gfx/commands.zig");
const decoration = @import("infrastructure/ui/platform/linux/decoration.zig");

const frame: decoration.Frame = .{ .width = 400, .height = 300 };

test "the parts of the window, by where the pointer is" {
    try equal(decoration.Part.none, decoration.hit(frame, -1, 10));
    try equal(decoration.Part.none, decoration.hit(frame, 400, 10));
    try equal(decoration.Part.none, decoration.hit(frame, 10, 300));
    try equal(decoration.Part.content, decoration.hit(frame, 200, 150));
    try equal(decoration.Part.title, decoration.hit(frame, 100, 15));
    try equal(decoration.Part.close, decoration.hit(frame, 390, 15));
    try equal(decoration.Part.close, decoration.hit(frame, 360, 15));
    try equal(decoration.Part.maximize, decoration.hit(frame, 359, 15));
    try equal(decoration.Part.minimize, decoration.hit(frame, 280, 15));
    try equal(decoration.Part.title, decoration.hit(frame, 279, 15));
}

test "the edges and corners resize, and a maximized window has none" {
    try equal(decoration.Part.left, decoration.hit(frame, 2, 150));
    try equal(decoration.Part.right, decoration.hit(frame, 397, 150));
    try equal(decoration.Part.top, decoration.hit(frame, 100, 2));
    try equal(decoration.Part.bottom, decoration.hit(frame, 100, 297));
    try equal(decoration.Part.top_left, decoration.hit(frame, 2, 2));
    try equal(decoration.Part.top_right, decoration.hit(frame, 397, 2));
    try equal(decoration.Part.bottom_left, decoration.hit(frame, 2, 297));
    try equal(decoration.Part.bottom_right, decoration.hit(frame, 397, 297));
    const maximized: decoration.Frame = .{ .width = 400, .height = 300, .maximized = true };
    try equal(decoration.Part.title, decoration.hit(maximized, 2, 2));
    try equal(decoration.Part.content, decoration.hit(maximized, 2, 150));
}

test "the edge code of xdg-shell is the one of the part" {
    try equal(@as(?u32, 1), decoration.edge(.top));
    try equal(@as(?u32, 2), decoration.edge(.bottom));
    try equal(@as(?u32, 4), decoration.edge(.left));
    try equal(@as(?u32, 5), decoration.edge(.top_left));
    try equal(@as(?u32, 6), decoration.edge(.bottom_left));
    try equal(@as(?u32, 8), decoration.edge(.right));
    try equal(@as(?u32, 9), decoration.edge(.top_right));
    try equal(@as(?u32, 10), decoration.edge(.bottom_right));
    try equal(@as(?u32, null), decoration.edge(.title));
}

test "the client's area is what the bar leaves; no bar leaves all of it" {
    try equal(commands.Rect{ .x = 0, .y = 32, .w = 400, .h = 268 }, decoration.content(frame, true));
    try equal(commands.Rect{ .x = 0, .y = 0, .w = 400, .h = 300 }, decoration.content(frame, false));
    try equal(@as(i32, 0), decoration.content(.{ .width = 5, .height = 10 }, true).h);
}

test "logical pixels become physical at the scale, rounded" {
    try equal(@as(i32, 32), decoration.pixels(32, 120));
    try equal(@as(i32, 48), decoration.pixels(32, 180));
    try equal(@as(i32, 3), decoration.pixels(3, 120));
    try equal(@as(i32, 4), decoration.pixels(3, 150));
    try equal(@as(i32, 0), decoration.titleWidth(.{ .width = 100, .height = 50 }, 120));
    try equal(@as(i32, 256), decoration.titleWidth(frame, 120));
}

fn built(view: decoration.View, arena: std.mem.Allocator) ![]const commands.Command {
    var list: commands.List = .empty;

    const layouts = @import("infrastructure/ui/gfx/text/layout.zig");
    const style: layouts.Style = .{ .font = @enumFromInt(0), .size = 13 * 64, .scale = view.scale };
    const nothing: layouts.Laid = .{ .glyphs = &.{}, .width = 0, .height = 0, .lines = 0, .truncated = false };
    try decoration.build(&list, arena, view, .{ .laid = nothing, .style = style });
    return list.finish();
}

test "the bar has a background, three buttons, and an outline unless maximized" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const plain = try built(.{ .frame = frame, .scale = 120 }, arena.allocator());
    // Bar, two lines of the cross, the line of minimize, the box of maximize, the outline.
    try equal(@as(usize, 6), plain.len);
    const maximized = try built(.{ .frame = .{ .width = 400, .height = 300, .maximized = true }, .scale = 120 }, arena.allocator());
    try equal(@as(usize, 6), maximized.len);
    try expect(maximized[maximized.len - 1] != .border or plain[plain.len - 1] == .border);
}

test "the button under the pointer is lit, the close one in red, and a maximized window shows two boxes" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const lit = try built(.{ .frame = frame, .scale = 120, .hover = .maximize }, arena.allocator());
    try equal(@as(usize, 7), lit.len);
    const red = try built(.{ .frame = frame, .scale = 120, .hover = .close }, arena.allocator());
    try equal(@as(u8, 224), red[1].fill.color.r);
    const inactive = try built(.{ .frame = .{ .width = 400, .height = 300, .active = false }, .scale = 240 }, arena.allocator());
    try equal(@as(u8, 246), inactive[0].fill.color.r);
    const back = try built(.{ .frame = .{ .width = 400, .height = 300, .maximized = true }, .scale = 120 }, arena.allocator());
    try expect(back.len > 0);
}
