// coverage: off
//! Entry point of the linux client: a Wayland window with its own frame around an empty page, until there is a UI.
//! The loop is the system's (socket, compositor), so it has no tests; what it calls does.
const std = @import("std");
const wire = @import("platform/linux/wayland/connection.zig");
const windows = @import("platform/linux/wayland/window.zig");
const decoration = @import("platform/decoration.zig");
const commands = @import("gfx/commands.zig");
const sources = @import("gfx/sources.zig");
const cpu = @import("gfx/cpu/render.zig");
const surfaces = @import("gfx/cpu/surface.zig");
const fonts = @import("gfx/font/font.zig");
const embedded = @import("gfx/font/embedded.zig");
const cache = @import("gfx/glyphs.zig");

const log = std.log.scoped(.client);
const title = "dracma";

pub fn main(init: std.process.Init) void {
    show(init) catch |err| log.err("{s}", .{@errorName(err)});
}

fn show(init: std.process.Init) !void {
    var path: [108]u8 = undefined;
    const env = init.environ_map;
    const socket = try wire.socketPath(&path, env.get("XDG_RUNTIME_DIR"), env.get("WAYLAND_DISPLAY"));
    var window: windows.Window = .init(try wire.connect(socket), title);
    defer window.close();
    try window.bindGlobals();
    try window.show();
    const faces = [_]fonts.Font{try .parse(embedded.bold)};
    var glyphs: cache.Glyphs = try .init(init.gpa, &faces, 512, 512);
    defer glyphs.deinit();
    var arena: std.heap.ArenaAllocator = .init(init.gpa);
    defer arena.deinit();
    while (!window.closed) {
        if (try window.canvas()) |canvas| {
            _ = arena.reset(.retain_capacity);
            try paint(arena.allocator(), &window, canvas, &faces[0], &glyphs);
            try window.present(canvas);
        }
        window.wait() catch |err| return failed(&window, err);
    }
}

fn paint(scratch: std.mem.Allocator, window: *const windows.Window, canvas: windows.Canvas, face: *const fonts.Font, glyphs: *cache.Glyphs) !void {
    var list: commands.List = .empty;
    const look: decoration.Look = .{ .title = title, .hover = window.pointer.hover, .scale = @intCast(window.scale) };
    try decoration.draw(&list, scratch, .{ .font = face, .id = @enumFromInt(0) }, window.size, look);
    glyphs.beginFrame();
    const surface: surfaces.Surface = .{ .pixels = canvas.pixels, .width = canvas.width, .height = canvas.height, .stride = canvas.width };
    var none: u8 = 0;
    const from: cpu.Sources = .{
        .glyphs = glyphs.source(),
        .images = .{ .context = &none, .pixelsFn = noImage },
        .background = .{ .r = 255, .g = 255, .b = 255, .a = 255 },
    };
    cpu.render(surface, try list.finish(), &.{surface.rect()}, from);
}

fn noImage(_: *anyopaque, _: commands.ImageId) ?sources.ImagePixels {
    return null;
}

/// The compositor's error, if it sent one, before the error itself.
fn failed(window: *const windows.Window, err: anyerror) anyerror {
    const fault = window.fault;
    if (fault.len > 0) log.err("wayland: object {d}, error {d}: {s}", .{ fault.object, fault.code, fault.text[0..fault.len] });
    return err;
}
