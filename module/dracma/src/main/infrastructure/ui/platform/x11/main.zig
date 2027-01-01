//! The X11 client, where there is no Wayland (`platform/linux/main.zig` chooses): opens the window and draws it when
//! something happens. The window manager draws the frame; all of the window is the app's.
// coverage: off
const std = @import("std");
const Allocator = std.mem.Allocator;

const logger = @import("commons/logger.zig");
const apps = @import("infrastructure/ui/platform/app.zig");
const system = @import("infrastructure/ui/platform/linux/system.zig");
const sessions = @import("infrastructure/ui/platform/x11/session.zig");
const windows = @import("infrastructure/ui/platform/x11/window.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.ui.platform.x11";
/// Only gives the memory of the session a context to point to: its functions ignore it.
var shm_context: u8 = 0;

pub fn run(init: std.process.Init, app: apps.App) !void {
    const display = init.environ_map.get("DISPLAY") orelse "";

    const setups = @import("infrastructure/ui/platform/x11/setup.zig");
    const address = setups.parseDisplay(display) orelse return error.UnsupportedDisplay;
    logger.trace(module_name, "connecting to the X server {s}", .{display});

    const x_system = @import("infrastructure/ui/platform/x11/system.zig");
    var connection = try x_system.connect(address.number);
    connection.woken = app.woken;
    logger.debug(module_name, "x11 socket opened", .{});
    defer {
        connection.close();
        logger.debug(module_name, "x11 socket closed", .{});
    }

    const layouts = @import("infrastructure/ui/platform/xkb/layout.zig");
    var locales: [5][]const u8 = undefined;
    var layout: layouts.Layout = try .init(init.gpa, system.reader, layouts.environmentSettings(init.environ_map, &locales));
    defer layout.deinit();
    logger.debug(module_name, "compose table read ({d} sequences)", .{layout.compose.table.sequences.len});
    const services: sessions.System = .{
        .memory = .{ .context = &shm_context, .createFn = system.createShm, .destroyFn = system.destroyShm },
        .files = system.files,
        .layout = layout.x11(),
    };
    const options: sessions.Options = .{
        .title = "dracma",
        .app_id = @import("infrastructure/ui/platform/linux/launcher.zig").app_id,
        .icon = &@import("infrastructure/ui/gfx.zig").images.window_icon,
        .screen = address.screen,
        .cookie = x_system.cookie(init.arena.allocator(), init.environ_map, address.number),
    };
    var session: sessions.Session = .init(init.gpa, services, options);
    logger.debug(module_name, "session created", .{});
    defer {
        session.deinit();
        logger.debug(module_name, "session released", .{});
    }
    const once = init.environ_map.get("DRACMA_EXIT_AFTER_FRAME") != null;
    try serve(init.gpa, connection, &session, .{ .app = app, .once = once });
}

/// The app and whether to leave after its first frame (`DRACMA_EXIT_AFTER_FRAME`, for the smoke test of the CI).
const RunAs = struct { app: apps.App, once: bool };

fn serve(gpa: Allocator, connection: system.Connection, session: *sessions.Session, run_as: RunAs) !void {
    var window: windows.Window = undefined;
    try window.init(gpa);
    logger.debug(module_name, "window created", .{});
    defer {
        window.deinit();
        logger.debug(module_name, "window released", .{});
    }
    try session.start();
    var scratch: std.heap.ArenaAllocator = .init(gpa);
    defer scratch.deinit();
    var presented = false;
    const round: Round = .{
        .connection = connection,
        .session = session,
        .window = &window,
        .scratch = &scratch,
        .app = run_as.app,
        .presented = &presented,
    };
    try loop(round, run_as.once);
    logger.trace(module_name, "shutting down, releasing resources", .{});
}

/// The rounds until the window closes; with `once`, until the first frame, then what the server says of it in half a
/// second (an error for that frame stops the client there).
fn loop(round: Round, once: bool) !void {
    while (try step(round)) if (once and round.presented.*) break;
    if (!once or !round.presented.*) return;
    const ready = try round.connection.wait(-1, 500);
    if (ready.socket) try read(round.connection, round.session);
    logger.info(module_name, "first frame presented, no error from the X server; leaving (DRACMA_EXIT_AFTER_FRAME)", .{});
}

/// What each round of the loop works with; all of it is `serve`'s and outlives the loop.
const Round = struct {
    connection: system.Connection,
    session: *sessions.Session,
    window: *windows.Window,
    scratch: *std.heap.ArenaAllocator,
    app: apps.App,
    /// Set when a frame went to the server (the round flushes it before it waits).
    presented: *bool,
};

/// One round: what the session has for the app, a frame if it asks for one, the requests sent, then wait for the
/// server or the time the app asked for. False when the window is closed.
fn step(round: Round) !bool {
    const session = round.session;
    try session.tick(system.now());
    var draw = false;
    while (session.pop()) |event| {
        if (event == .close) return false;
        draw = try round.app.event(event, host(session)) or draw;
    }
    if (due(round.app)) draw = true;
    if (draw and session.window != 0) try present(round);
    _ = round.scratch.reset(.retain_capacity);
    try flush(round.connection, session);
    if (session.queue.items.len > 0) return true;
    const ready = try round.connection.wait(-1, timeout(session, round.app));
    if (ready.interrupted) {
        logger.debug(module_name, "SIGINT or SIGTERM, leaving the event loop", .{});
        return false;
    }
    // An answer arrived: the frame takes it, and goes out before the next wait.
    if (ready.woken and round.presented.* and session.window != 0) try present(round);
    if (ready.socket) try read(round.connection, session);
    return true;
}

/// What the server sent, to the session.
fn read(connection: system.Connection, session: *sessions.Session) !void {
    var input: [16384]u8 = undefined;
    var fds: [system.max_fds]i32 = undefined;
    const received = try connection.receive(&input, &fds);
    for (received.fds) |fd| system.files.close(fd);
    try session.feed(input[0..received.bytes]);
}

fn present(round: Round) !void {
    const scratch = round.scratch.allocator();
    const session = round.session;
    const area = windows.Window.content(session);
    const frame: apps.Frame = .{ .area = area, .scale = session.scale, .fonts = &round.window.font_list, .now = system.now() };
    try round.window.present(session, scratch, try round.app.draw(scratch, frame));
    round.presented.* = true;
}

fn host(session: *sessions.Session) apps.Host {
    return .{ .context = session, .copyFn = copy, .pasteFn = paste };
}

fn copy(context: *anyopaque, text: []const u8) anyerror!bool {
    const session: *sessions.Session = @ptrCast(@alignCast(context));
    return session.copy(text);
}

fn paste(context: *anyopaque) anyerror!void {
    const session: *sessions.Session = @ptrCast(@alignCast(context));
    return session.paste();
}

/// Until the end of the wait of a paste or the time the app asked for, forever when neither.
fn timeout(session: *const sessions.Session, app: apps.App) i32 {
    const asked = app.wake();
    const at = if (session.deadline()) |paste_at| @min(paste_at, asked orelse paste_at) else asked orelse return -1;
    return @intCast(std.math.clamp(at - system.now(), 0, 60_000));
}

fn due(app: apps.App) bool {
    const at = app.wake() orelse return false;
    return at <= system.now();
}

fn flush(connection: system.Connection, session: *sessions.Session) !void {
    if (session.out.bytes.items.len == 0) return;
    try connection.send(session.out.bytes.items, session.out.fds.items);
    session.out.clear();
}
