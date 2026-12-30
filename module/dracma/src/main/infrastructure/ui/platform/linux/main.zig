//! Entry point of the linux client: opens the window and draws it when something happens (never in a loop of its own).
//! The window draws its decoration; what is inside is the app's, which gets the events and the clipboard (`Host`).
// coverage: off
const std = @import("std");
const Allocator = std.mem.Allocator;

const logger = @import("commons/logger.zig");
const apps = @import("infrastructure/ui/platform/app.zig");
const launcher = @import("infrastructure/ui/platform/linux/launcher.zig");
const sessions = @import("infrastructure/ui/platform/linux/session.zig");
const system = @import("infrastructure/ui/platform/linux/system.zig");
const windows = @import("infrastructure/ui/platform/linux/window.zig");
const xcursor = @import("infrastructure/ui/platform/linux/xcursor.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.ui.platform.linux";
pub fn main(init: std.process.Init, app: apps.App) void {
    const environment = init.environ_map;
    // Before the window: the desktop looks for its icon when it is shown.
    list(init) catch |err| logger.warn(module_name, "desktop entry not written: {t}", .{err});

    const backends = @import("infrastructure/ui/platform/linux/backend.zig");
    const backend = backends.pick(environment.get("WAYLAND_DISPLAY"), environment.get("DISPLAY"));

    const x11 = @import("infrastructure/ui/platform/x11/main.zig");
    const done = if (backend == .x11) x11.run(init, app) else run(init, app);
    done catch |err| logger.@"error"(module_name, "stopped by error: {t}", .{err});
    logger.info(module_name, "application finished", .{});
}

/// What the context of the `ShmSource` points to: `system` needs none.
var shm_context: u8 = 0;

/// Keeps the app's entry and icon where the desktop looks for them. Not with `DRACMA_CONFIG`: the entry would open the
/// app without it, on another configuration.
fn list(init: std.process.Init) !void {
    const environment = init.environ_map;
    if (environment.get("DRACMA_CONFIG") != null) return;
    // Closed at once: the icon read to be compared would stay as long as the app.
    var kept: std.heap.ArenaAllocator = .init(init.gpa);
    defer kept.deinit();
    const arena = kept.allocator();
    const where = try launcher.dataHome(arena, environment.get("XDG_DATA_HOME"), environment.get("HOME")) orelse return error.NoHome;
    const args = try init.minimal.args.toSlice(arena);
    const executable = try std.process.executablePathAlloc(init.io, arena);
    const program: launcher.Program = .{
        .path = launcher.programPath(executable, environment.get("APPIMAGE"), environment.get("APPDIR")),
        .mode = if (args.len > 1) args[1] else "",
    };
    const dir = try std.Io.Dir.cwd().createDirPathOpen(init.io, where, .{});
    defer dir.close(init.io);
    if (try launcher.install(init.io, arena, dir, where, program)) logger.debug(module_name, "desktop entry written", .{});
}

fn run(init: std.process.Init, app: apps.App) !void {
    logger.trace(module_name, "starting", .{});
    const runtime = init.environ_map.get("XDG_RUNTIME_DIR") orelse return error.NoRuntimeDir;
    const display = init.environ_map.get("WAYLAND_DISPLAY") orelse "wayland-0";
    logger.trace(module_name, "connecting to {s}/{s}", .{ runtime, display });
    var connection = try system.Connection.open(runtime, display);
    connection.woken = app.woken;
    defer {
        connection.close();
        logger.debug(module_name, "wayland socket closed", .{});
    }
    logger.debug(module_name, "wayland socket opened", .{});

    const buffers = @import("infrastructure/ui/platform/linux/buffers.zig");
    const source: buffers.ShmSource = .{ .context = &shm_context, .createFn = system.createShm, .destroyFn = system.destroyShm };

    const layouts = @import("infrastructure/ui/platform/xkb/layout.zig");
    var locales: [5][]const u8 = undefined;
    var layout: layouts.Layout = try .init(init.gpa, system.reader, layouts.environmentSettings(init.environ_map, &locales));
    defer layout.deinit();
    logger.debug(module_name, "compose table read ({d} sequences)", .{layout.compose.table.sequences.len});
    var services: sessions.System = .{ .files = system.files, .keymap = layout.keymap() };
    var themes: xcursor.Themes = .init(init.gpa, cursorSettings(init.environ_map), system.reader);
    defer themes.deinit();
    services.cursors = themes.source();
    const options: sessions.Options = .{ .title = "dracma", .app_id = launcher.app_id };
    var session: sessions.Session = try .init(init.gpa, source, services, options);
    defer {
        session.deinit();
        logger.debug(module_name, "session released", .{});
    }
    logger.debug(module_name, "session created", .{});
    const once = init.environ_map.get("DRACMA_EXIT_AFTER_FRAME") != null;
    try serve(init.gpa, connection, &session, .{ .app = app, .once = once });
}

/// Where the cursor themes are and which one, as the environment says.
fn cursorSettings(environment: *const std.process.Environ.Map) xcursor.Settings {
    const size = environment.get("XCURSOR_SIZE") orelse "24";
    return .{
        .path = environment.get("XCURSOR_PATH"),
        .theme = environment.get("XCURSOR_THEME"),
        .size = std.fmt.parseInt(u32, size, 10) catch 24,
        .data_home = environment.get("XDG_DATA_HOME"),
        .home = environment.get("HOME"),
    };
}

/// The window and the frame arena live as long as the event loop; each is released, and logged, when it ends.
fn serve(gpa: Allocator, connection: system.Connection, session: *sessions.Session, run_as: RunAs) !void {
    var window: windows.Window = undefined;
    try window.init(gpa);
    defer {
        window.deinit();
        logger.debug(module_name, "window released (fonts, buffers, frame state)", .{});
    }
    logger.debug(module_name, "window created", .{});
    try session.start();
    logger.debug(module_name, "session started, entering event loop", .{});
    var scratch: std.heap.ArenaAllocator = .init(gpa);
    defer {
        scratch.deinit();
        logger.debug(module_name, "frame arena released", .{});
    }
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

/// One round: the time for the key held, what the session has for the app, a frame if it asks for one, the requests
/// sent, then wait for the compositor, the pipe of a paste or the next repetition of a key. False when the window is
/// closed.
fn step(round: Round) !bool {
    const connection = round.connection;
    const session = round.session;
    try session.tick(system.now());
    var draw = false;
    while (session.pop()) |event| {
        if (event == .close) {
            logger.debug(module_name, "close asked, leaving the event loop", .{});
            return false;
        }
        draw = try round.app.event(event, host(session)) or draw;
    }
    if (due(round.app)) draw = true;
    if (draw) try present(round);
    _ = round.scratch.reset(.retain_capacity);
    try flush(connection, session);
    if (session.queue.items.len > 0) return true;
    const ready = try connection.wait(session.pasting() orelse -1, timeout(session, round.app));
    if (ready.interrupted) {
        logger.debug(module_name, "SIGINT or SIGTERM, leaving the event loop", .{});
        return false;
    }
    if (ready.other) try readPaste(session);
    // An answer arrived: the frame takes it, and goes out before the next wait.
    if (ready.woken and round.presented.*) try present(round);
    if (ready.socket) try read(connection, session);
    return true;
}

/// The rounds until the window closes; with `once`, until the first frame, then what the compositor says of it in half a
/// second (a protocol error in that frame stops the client there).
fn loop(round: Round, once: bool) !void {
    while (try step(round)) if (once and round.presented.*) break;
    if (!once or !round.presented.*) return;
    const ready = try round.connection.wait(-1, 500);
    if (ready.socket) try read(round.connection, round.session);
    logger.info(module_name, "first frame presented, no error from the compositor; leaving (DRACMA_EXIT_AFTER_FRAME)", .{});
}

/// What the compositor sent, to the session.
fn read(connection: system.Connection, session: *sessions.Session) !void {
    var input: [4096]u8 = undefined;
    var fds: [system.max_fds]i32 = undefined;
    const received = try connection.receive(&input, &fds);
    try session.feed(input[0..received.bytes], received.fds);
}

/// The app and whether to leave after its first frame (`DRACMA_EXIT_AFTER_FRAME`, for the smoke test of the CI).
const RunAs = struct { app: apps.App, once: bool };

/// What one round of the loop works with.
const Round = struct {
    connection: system.Connection,
    session: *sessions.Session,
    window: *windows.Window,
    scratch: *std.heap.ArenaAllocator,
    app: apps.App,
    /// Set when a frame went to the compositor (the round flushes it before it waits).
    presented: *bool,
};

/// The app's frame in the client's area, drawn under the decoration.
fn present(round: Round) !void {
    const scratch = round.scratch.allocator();
    const geometry = round.session.geometry;
    const frame: apps.Frame = .{ .area = round.session.content(), .scale = geometry.scale, .fonts = &round.window.font_list, .now = system.now() };
    try round.window.present(round.session, scratch, try round.app.draw(scratch, frame));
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

/// Until the next repetition of a key, the end of the wait of a paste or the time the app asked for, forever when none.
fn timeout(session: *const sessions.Session, app: apps.App) i32 {
    const key = session.deadline();
    const asked = app.wake();
    const soonest = if (key) |at| @min(at, asked orelse at) else asked orelse return -1;
    return @intCast(std.math.clamp(soonest - system.now(), 0, 60_000));
}

/// Whether the time the app asked for a frame has come.
fn due(app: apps.App) bool {
    const at = app.wake() orelse return false;
    return at <= system.now();
}

fn readPaste(session: *sessions.Session) !void {
    const fd = session.pasting() orelse return;
    var chunk: [4096]u8 = undefined;
    const got = system.readPipe(fd, &chunk);
    if (got == 0) return session.pasteDone();
    try session.pasteData(chunk[0..got]);
}

fn flush(connection: system.Connection, session: *sessions.Session) !void {
    if (session.out.bytes.items.len == 0) return;
    try connection.send(session.out.bytes.items, session.out.fds.items);
    session.out.clear();
}
