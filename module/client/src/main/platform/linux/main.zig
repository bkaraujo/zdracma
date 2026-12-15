//! Entry point of the linux client: opens the window and draws it when something happens (never in a loop of its own).
//! For now the window shows the decoration and a sample that echoes the input (typed text, Control+C and Control+V
//! with the clipboard, the pointer, the wheel); the app and its screens come later.
// coverage: off
const std = @import("std");
const logger = @import("commons/logger.zig");
const system = @import("platform/linux/system.zig");
const sessions = @import("platform/linux/session.zig");
const windows = @import("platform/linux/window.zig");
const buffers = @import("platform/linux/buffers.zig");
const xkb = @import("platform/linux/xkb.zig");
const events = @import("platform/event.zig");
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
    var layout = xkb.Xkb.open();
    defer if (layout) |*opened| opened.close();
    if (layout == null) logger.warn("client", "libxkbcommon not found: the keyboard is not read", .{});
    var services: sessions.System = .{ .files = system.files };
    if (layout) |*opened| services.keymap = opened.keymap();
    const options: sessions.Options = .{ .title = "dracma", .app_id = "br.comunidade.dracma" };
    var session: sessions.Session = try .init(init.gpa, source, services, options);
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

/// One round: the time for the key held, what the session has for the app, a frame if it asks for one, the requests
/// sent, then wait for the compositor, the pipe of a paste or the next repetition of a key. False when the window is
/// closed.
fn step(connection: system.Connection, session: *sessions.Session, window: *windows.Window, scratch: *std.heap.ArenaAllocator) !bool {
    try session.tick(system.now());
    var draw = false;
    while (session.pop()) |event| {
        if (event == .close) {
            logger.debug("client", "close asked, leaving the event loop", .{});
            return false;
        }
        draw = try sample.handle(session, event) or draw;
    }
    if (draw) try window.present(session, scratch.allocator(), try sample.draw(scratch.allocator(), window, session));
    _ = scratch.reset(.retain_capacity);
    try flush(connection, session);
    if (session.queue.items.len > 0) return true;
    const ready = try connection.wait(session.pasting() orelse -1, timeout(session));
    if (ready.other) try readPaste(session);
    if (!ready.socket) return true;
    var input: [4096]u8 = undefined;
    var fds: [system.max_fds]i32 = undefined;
    const received = try connection.receive(&input, &fds);
    try session.feed(input[0..received.bytes], received.fds);
    return true;
}

/// Until the next repetition of a key, forever when none.
fn timeout(session: *const sessions.Session) i32 {
    const due = session.deadline() orelse return -1;
    return @intCast(std.math.clamp(due - system.now(), 0, 1000));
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

/// What the window shows for now: what was typed and pasted, and the last thing the pointer did.
const sample = struct {
    var typed: [256]u8 = undefined;
    var typed_len: usize = 0;
    var pointer: [96]u8 = undefined;
    var pointer_len: usize = 0;

    /// True when the window must be drawn again.
    fn handle(session: *sessions.Session, event: events.Event) !bool {
        switch (event) {
            .configure, .redraw => return true,
            .text => |text| append(text.slice()),
            .paste => |text| append(text),
            .key => |press| return key(session, press),
            .focus => |focused| logger.debug("client", "keyboard focus: {}", .{focused}),
            .pointer_motion => |at| say("pointer at {d}, {d}", .{ at.x, at.y }),
            .pointer_leave => say("pointer left", .{}),
            .button => |click| say("{t} {s} at {d}, {d}", .{ click.button, if (click.pressed) "pressed" else "released", click.x, click.y }),
            .scroll => |wheel| say("scroll {d}, {d} (steps {d}, {d})", .{ wheel.dx, wheel.dy, wheel.steps_x, wheel.steps_y }),
            .close => {},
        }
        return true;
    }

    fn key(session: *sessions.Session, press: events.KeyPress) !bool {
        logger.debug("client", "key {t} {d} pressed={} repeat={}", .{ press.key, press.codepoint, press.pressed, press.repeat });
        if (!press.pressed) return false;
        if (press.key == .backspace) erase();
        if (press.modifiers.control and press.codepoint == 'c') _ = try session.copy(typed[0..typed_len]);
        if (press.modifiers.control and press.codepoint == 'v') try session.paste();
        return true;
    }

    /// The last character typed.
    fn erase() void {
        while (typed_len > 0) {
            typed_len -= 1;
            if (typed[typed_len] & 0xC0 != 0x80) return;
        }
    }

    fn append(text: []const u8) void {
        const room = @min(text.len, typed.len - typed_len);
        @memcpy(typed[typed_len..][0..room], text[0..room]);
        typed_len += room;
    }

    fn say(comptime format: []const u8, args: anytype) void {
        const written = std.fmt.bufPrint(&pointer, format, args) catch &pointer;
        pointer_len = written.len;
    }

    /// A panel with the word, then the text typed and the pointer, inside the client's area.
    fn draw(scratch: Allocator, window: *windows.Window, session: *sessions.Session) ![]const commands.Command {
        const area = session.content();
        var list: commands.List = .empty;
        try list.fill(scratch, .{ .rect = area, .color = .{ .r = 250, .g = 250, .b = 252, .a = 255 } });
        const panel: commands.Rect = .{ .x = area.x + 40, .y = area.y + 40, .w = @max(area.w - 80, 0), .h = 120 };
        try list.fill(scratch, .{ .rect = panel, .radius = 12, .color = .{ .r = 40, .g = 110, .b = 200, .a = 255 } });
        const white: commands.Color = .{ .r = 255, .g = 255, .b = 255, .a = 255 };
        const ink: commands.Color = .{ .r = 36, .g = 36, .b = 40, .a = 255 };
        const scale = session.geometry.scale;
        try line(&list, scratch, window, .{ .text = "dracma", .size = 32, .scale = scale, .at = .{ panel.x + 24, panel.y + 24 }, .color = white });
        const below = panel.y + panel.h + 24;
        try line(&list, scratch, window, .{ .text = typed[0..typed_len], .size = 18, .scale = scale, .at = .{ panel.x, below }, .color = ink });
        const status = pointer[0..pointer_len];
        try line(&list, scratch, window, .{ .text = status, .size = 14, .scale = scale, .at = .{ panel.x, below + 48 }, .color = ink });
        return list.finish();
    }

    const Line = struct { text: []const u8, size: u16, scale: u16, at: [2]i32, color: commands.Color };

    fn line(list: *commands.List, scratch: Allocator, window: *windows.Window, spec: Line) !void {
        const style: layouts.Style = .{ .font = @enumFromInt(0), .size = spec.size * 64, .scale = spec.scale };
        const laid = try layouts.layout(scratch, &window.font_list[0], style, spec.text, .{});
        try layouts.emit(list, scratch, laid, style, spec.at, spec.color);
    }
};
