//! The `wl_pointer` of the session. Over the title bar and the borders it lights the buttons and moves, resizes,
//! maximizes, minimizes or closes the window, and a double click on the title maximizes it or gives back its size;
//! over the app's area its motion, buttons and wheel are events for the app, in physical pixels. A button pressed over
//! the app's area keeps the pointer the app's until it is released.
const std = @import("std");

const events = @import("infrastructure/ui/platform/event.zig");
const cursors = @import("infrastructure/ui/platform/linux/cursor.zig");
const decoration = @import("infrastructure/ui/platform/linux/decoration.zig");
const protocol = @import("infrastructure/ui/platform/linux/protocol.zig");
const sessions = @import("infrastructure/ui/platform/linux/session.zig");
const Error = sessions.Error;
const Session = sessions.Session;
const wire = @import("infrastructure/ui/platform/linux/wire.zig");

/// Two presses on the title bar at most this far apart, in time and in logical pixels, are a double click.
const double_click_ms = 400;
const double_click_px = 5;

/// A press on the title bar: when (the compositor's milliseconds) and where (logical pixels).
pub const Press = struct { time: u32, x: i32, y: i32 };

/// The pointer of the session, between one event of the compositor and the next.
pub const Pointer = struct {
    /// Under the pointer, as `decoration.hit` says; `content` is the app's area.
    hover: decoration.Part = .none,
    /// The last `serial` of the pointer.
    serial: u32 = 0,
    /// Where it is, in logical pixels of the window in 1/256 (24.8), as the compositor says.
    x: i32 = 0,
    y: i32 = 0,
    /// Buttons pressed over the app's area and not released yet.
    held: u8 = 0,
    /// The wheel since the last frame, and whether it moved.
    scroll: events.Scroll = .{},
    scrolled: bool = false,
    /// Its image.
    cursor: cursors.Cursor = .{},
    /// The last press on the title bar that did not end a double click.
    title_press: ?Press = null,
};

pub fn on(session: *Session, opcode: u16, args: *wire.Args) Error!void {
    const pointer = &session.pointer;
    switch (@as(protocol.Pointer, @enumFromInt(opcode))) {
        .enter => {
            pointer.serial = try args.uint();
            cursors.entered(session, pointer.serial);
            _ = try args.uint();
            try moved(session, args);
        },
        .leave => {
            pointer.held = 0;
            cursors.entered(session, 0);
            try setHover(session, .none);
        },
        .motion => {
            _ = try args.uint();
            try moved(session, args);
        },
        .button => try button(session, args),
        .axis => try axis(session, args),
        .axis_discrete => try notch(session, args),
        .frame => try flush(session),
        else => {},
    }
}

/// The seat has no pointer any more: nothing is held nor under it, and its image goes with it.
pub fn gone(session: *Session) Error!void {
    session.pointer.held = 0;
    session.pointer.scroll = .{};
    session.pointer.scrolled = false;
    try cursors.detach(session);
    try setHover(session, .none);
}

/// What is under the pointer: with no bar to draw, all of the window is the app's.
fn hit(session: *const Session) decoration.Part {
    const pointer = session.pointer;
    const frame = session.geometry.frame();
    const x = pointer.x >> 8;
    const y = pointer.y >> 8;
    if (session.decorated()) return decoration.hit(frame, x, y);
    return if (x < 0 or y < 0 or x >= frame.width or y >= frame.height) .none else .content;
}

/// 24.8 logical pixels in physical ones, in 1/`fraction`.
fn physical(value: i32, scale: u16, fraction: i64) i32 {
    return @intCast(@divFloor(@as(i64, value) * scale * fraction, 120 * 256));
}

fn position(session: *const Session) events.Position {
    const scale = session.geometry.scale;
    return .{ .x = physical(session.pointer.x, scale, 1), .y = physical(session.pointer.y, scale, 1) };
}

/// The pointer is at the position the arguments hold.
fn moved(session: *Session, args: *wire.Args) Error!void {
    session.pointer.x = try args.fixed();
    session.pointer.y = try args.fixed();
    const part: decoration.Part = if (session.pointer.held > 0) .content else hit(session);
    try setHover(session, part);
    if (part == .content) try session.queue.append(session.gpa, .{ .pointer_motion = position(session) });
}

/// The app is told when the pointer leaves its area; the decoration is drawn again when its buttons light up or out;
/// the pointer's image follows the part under it.
fn setHover(session: *Session, part: decoration.Part) Error!void {
    const before = session.pointer.hover;
    session.pointer.hover = part;
    if (part != .none) try cursors.show(session, cursors.of(part));
    if (before == part) return;
    if (before == .content) try session.queue.append(session.gpa, .pointer_leave);
    const shown = [_]decoration.Part{ .close, .maximize, .minimize };
    const lit = std.mem.indexOfScalar(decoration.Part, &shown, before) != null;
    if (lit or std.mem.indexOfScalar(decoration.Part, &shown, part) != null) try session.queue.append(session.gpa, .redraw);
}

fn button(session: *Session, args: *wire.Args) Error!void {
    session.pointer.serial = try args.uint();
    session.input_serial = session.pointer.serial;
    const time = try args.uint();
    const code = try args.uint();
    const pressed = try args.uint() == protocol.button_pressed;
    if (session.pointer.hover == .content) return click(session, code, pressed);
    if (code == protocol.button_left and pressed) try press(session, time);
}

fn mouseButton(code: u32) events.MouseButton {
    return switch (code) {
        protocol.button_left => .left,
        protocol.button_right => .right,
        protocol.button_middle => .middle,
        else => .other,
    };
}

/// A button over the app's area; once all are released, the pointer goes back to what is under it.
fn click(session: *Session, code: u32, pressed: bool) Error!void {
    const pointer = &session.pointer;
    pointer.held = if (pressed) pointer.held +| 1 else pointer.held -| 1;
    const where = position(session);
    const event: events.Button = .{
        .button = mouseButton(code),
        .pressed = pressed,
        .x = where.x,
        .y = where.y,
        .modifiers = session.keyboard.modifiers,
    };
    try session.queue.append(session.gpa, .{ .button = event });
    if (pointer.held == 0) try setHover(session, hit(session));
}

/// A click on the part of the decoration under the pointer, at `time`.
fn press(session: *Session, time: u32) Error!void {
    const toplevel = session.ids.get(.toplevel);
    const seat = session.ids.get(.seat);
    const serial = session.pointer.serial;
    const hover = session.pointer.hover;
    if (decoration.edge(hover)) |side| return session.out.send(toplevel, @intFromEnum(protocol.Toplevel.resize), .{ seat, serial, side });
    const request: ?protocol.Toplevel = switch (hover) {
        .title => if (doubled(&session.pointer, time)) toggled(session) else .move,
        .minimize => .set_minimized,
        .maximize => toggled(session),
        else => null,
    };
    if (request == .move) return session.out.send(toplevel, @intFromEnum(protocol.Toplevel.move), .{ seat, serial });
    if (request) |kind| return session.out.send(toplevel, @intFromEnum(kind), .{});
    if (hover == .close) try session.queue.append(session.gpa, .close);
}

/// Maximizes the window, or gives back its size when it is maximized.
fn toggled(session: *const Session) protocol.Toplevel {
    return if (session.geometry.maximized) .unset_maximized else .set_maximized;
}

/// Whether this press on the title bar, at `time`, ends a double click; a press that does is not the first of the next.
/// The compositor's clock wraps, so the time apart is a wrapping difference.
fn doubled(pointer: *Pointer, time: u32) bool {
    const now: Press = .{ .time = time, .x = pointer.x >> 8, .y = pointer.y >> 8 };
    const last = pointer.title_press;
    pointer.title_press = now;
    const before = last orelse return false;
    if (now.time -% before.time > double_click_ms) return false;
    if (@abs(now.x - before.x) > double_click_px or @abs(now.y - before.y) > double_click_px) return false;
    pointer.title_press = null;
    return true;
}

/// The wheel or the touchpad, in 24.8 logical pixels: kept until the frame ends, at once when there are no frames.
fn axis(session: *Session, args: *wire.Args) Error!void {
    _ = try args.uint();
    const horizontal = try args.uint() == protocol.axis_horizontal;
    const amount = physical(try args.fixed(), session.geometry.scale, 64);
    const scroll = &session.pointer.scroll;
    if (horizontal) scroll.dx += amount else scroll.dy += amount;
    session.pointer.scrolled = true;
    if (sessions.seatVersion(session) < protocol.seat_frames) try flush(session);
}

/// The notches of a wheel, before the `axis` of the same frame.
fn notch(session: *Session, args: *wire.Args) Error!void {
    const horizontal = try args.uint() == protocol.axis_horizontal;
    const steps = try args.int();
    const scroll = &session.pointer.scroll;
    if (horizontal) scroll.steps_x += steps else scroll.steps_y += steps;
    session.pointer.scrolled = true;
}

/// The end of a frame: what the wheel did in it goes to the app, if the pointer is over its area.
fn flush(session: *Session) Error!void {
    const pointer = &session.pointer;
    if (!pointer.scrolled) return;
    var scroll = pointer.scroll;
    pointer.scroll = .{};
    pointer.scrolled = false;
    if (pointer.hover != .content) return;
    const where = position(session);
    scroll.x = where.x;
    scroll.y = where.y;
    scroll.modifiers = session.keyboard.modifiers;
    try session.queue.append(session.gpa, .{ .scroll = scroll });
}
