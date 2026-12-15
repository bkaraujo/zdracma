//! Entry point of the linux client: opens the window and draws it when something happens (never in a loop of its own).
//! For now the window shows the decoration and a sample; the app and its screens come later.
// coverage: off
const std = @import("std");
const logger = @import("commons/logger.zig");
const system = @import("platform/linux/system.zig");
const sessions = @import("platform/linux/session.zig");
const windows = @import("platform/linux/window.zig");
const buffers = @import("platform/linux/buffers.zig");
const commands = @import("gfx/commands.zig");
const layouts = @import("gfx/text/layout.zig");
const Allocator = std.mem.Allocator;

pub fn main(init: std.process.Init) void {
    logger.init(init.gpa);
    logger.useEnvironment(init.environ_map);
    defer logger.deinit();
    run(init) catch |err| logger.@"error"("client", "stopped by error: {t}", .{err});
    logger.info("client", "application finished", .{});
}

var shm_context: u8 = 0;

fn run(init: std.process.Init) !void {
    logger.debug("client", "starting", .{});
    const runtime = init.environ_map.get("XDG_RUNTIME_DIR") orelse return error.NoRuntimeDir;
    const display = init.environ_map.get("WAYLAND_DISPLAY") orelse "wayland-0";
    logger.debug("client", "connecting to {s}/{s}", .{ runtime, display });
    const connection = try system.Connection.open(runtime, display);
    defer {
        connection.close();
        logger.debug("client", "wayland socket closed", .{});
    }
    logger.debug("client", "wayland socket open", .{});
    const source: buffers.ShmSource = .{ .context = &shm_context, .createFn = system.createShm, .destroyFn = system.destroyShm };
    var session: sessions.Session = try .init(init.gpa, source, .{ .title = "dracma", .app_id = "br.comunidade.dracma" });
    defer {
        session.deinit();
        logger.debug("client", "session released", .{});
    }
    logger.debug("client", "session created", .{});
    try serve(init.gpa, connection, &session);
}

/// The window and the frame arena live as long as the event loop; each is released, and logged, when it ends.
fn serve(gpa: Allocator, connection: system.Connection, session: *sessions.Session) !void {
    var window: windows.Window = undefined;
    try window.init(gpa);
    defer {
        window.deinit();
        logger.debug("client", "window released (fonts, buffers, frame state)", .{});
    }
    logger.debug("client", "window created", .{});
    try session.start();
    logger.debug("client", "session started, entering event loop", .{});
    var scratch: std.heap.ArenaAllocator = .init(gpa);
    defer {
        scratch.deinit();
        logger.debug("client", "frame arena released", .{});
    }
    while (try step(connection, session, &window, &scratch)) {}
    logger.debug("client", "shutting down, releasing resources", .{});
}

/// One round: what the session has for the app, a frame if it asks for one, the requests sent, then wait for the
/// compositor and read. False when the window is closed.
fn step(connection: system.Connection, session: *sessions.Session, window: *windows.Window, scratch: *std.heap.ArenaAllocator) !bool {
    var draw = false;
    while (session.pop()) |event| switch (event) {
        .close => {
            logger.debug("client", "close button clicked, leaving the event loop", .{});
            return false;
        },
        .configure, .redraw => draw = true,
    };
    if (draw) try window.present(session, scratch.allocator(), try sample(scratch.allocator(), window, session));
    _ = scratch.reset(.retain_capacity);
    try flush(connection, session);
    if (session.queue.items.len > 0 or !try connection.wait(-1)) return true;
    var input: [4096]u8 = undefined;
    try session.feed(input[0..try connection.receive(&input)]);
    return true;
}

fn flush(connection: system.Connection, session: *sessions.Session) !void {
    if (session.out.bytes.items.len == 0) return;
    try connection.send(session.out.bytes.items, session.out.fds.items);
    session.out.clear();
}

/// A panel and a word, inside the client's area.
fn sample(scratch: Allocator, window: *windows.Window, session: *sessions.Session) ![]const commands.Command {
    const area = session.content();
    var list: commands.List = .empty;
    try list.fill(scratch, .{ .rect = area, .color = .{ .r = 250, .g = 250, .b = 252, .a = 255 } });
    const panel: commands.Rect = .{ .x = area.x + 40, .y = area.y + 40, .w = @max(area.w - 80, 0), .h = 120 };
    try list.fill(scratch, .{ .rect = panel, .radius = 12, .color = .{ .r = 40, .g = 110, .b = 200, .a = 255 } });
    const style: layouts.Style = .{ .font = @enumFromInt(0), .size = 32 * 64, .scale = session.geometry.scale };
    const laid = try layouts.layout(scratch, &window.font_list[0], style, "dracma", .{});
    const white: commands.Color = .{ .r = 255, .g = 255, .b = 255, .a = 255 };
    try layouts.emit(&list, scratch, laid, style, .{ panel.x + 24, panel.y + 24 }, white);
    return list.finish();
}
