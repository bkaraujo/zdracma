const std = @import("std");
const equal = std.testing.expectEqual;

const placement = @import("infrastructure/ui/platform/placement.zig");

test "the window is half of a monitor up to Full HD, and Full HD on a monitor bigger on both sides" {
    const cases = [_]struct { monitor: [2]u32, window: [2]u32 }{
        .{ .monitor = .{ 1920, 1080 }, .window = .{ 960, 540 } },
        .{ .monitor = .{ 1366, 768 }, .window = .{ 683, 384 } },
        .{ .monitor = .{ 1280, 1024 }, .window = .{ 640, 512 } },
        .{ .monitor = .{ 2560, 1440 }, .window = .{ 1920, 1080 } },
        .{ .monitor = .{ 3840, 2160 }, .window = .{ 1920, 1080 } },
        // Bigger on one side only: a Full HD window would fill it, so half.
        .{ .monitor = .{ 1920, 1200 }, .window = .{ 960, 600 } },
        .{ .monitor = .{ 2560, 1080 }, .window = .{ 1280, 540 } },
        .{ .monitor = .{ 1, 1 }, .window = .{ 1, 1 } },
    };
    for (cases) |case| try equal(case.window, placement.size(case.monitor));
}

test "the window is in the middle of the monitor, wherever the monitor is on the screen" {
    const right: placement.Rect = .{ .x = 1920, .y = 0, .width = 2560, .height = 1440 };
    try equal(placement.Rect{ .x = 2240, .y = 180, .width = 1920, .height = 1080 }, placement.place(right));
    const alone: placement.Rect = .{ .width = 1920, .height = 1080 };
    try equal(placement.Rect{ .x = 480, .y = 270, .width = 960, .height = 540 }, placement.place(alone));
    const above: placement.Rect = .{ .x = -100, .y = -1080, .width = 1366, .height = 768 };
    try equal(placement.Rect{ .x = 241, .y = -888, .width = 683, .height = 384 }, placement.place(above));
    // A window wider than the monitor sticks out evenly on both sides.
    try equal(placement.Rect{ .x = -50, .y = 25, .width = 200, .height = 50 }, placement.center(.{ .width = 100, .height = 100 }, .{ 200, 50 }));
}

test "Wayland sizes the window in logical pixels: the monitor's pixels over its scale, never 0" {
    try equal([2]i32{ 960, 540 }, placement.logical(placement.size(.{ 3840, 2160 }), 2));
    try equal([2]i32{ 1920, 1080 }, placement.logical(.{ 1920, 1080 }, 1));
    try equal([2]i32{ 1920, 1080 }, placement.logical(.{ 1920, 1080 }, 0));
    try equal([2]i32{ 1, 1 }, placement.logical(.{ 1, 1 }, 3));
}
