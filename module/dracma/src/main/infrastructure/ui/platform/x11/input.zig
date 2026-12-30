//! The pointer and the keyboard of the X11 window. The server draws the frame and its borders (the window manager), so
//! all of the window is the app's: motion, buttons and the wheel (buttons 4 to 7) are events for it, in the window's
//! pixels. Keys go through the layout of the system (`platform/xkb`, from the server's tables of keysyms and of
//! modifiers), with the modifiers and the group of each event. The server repeats a held key as a release and a press
//! at the same time: those pairs are told apart and the press is a repetition. A repetition sooner than
//! `keyboard.min_delay` after the press, or with other modifiers than the press had, is not told (and none after it,
//! until the next press): a quick tap is one key.
const std = @import("std");

const events = @import("infrastructure/ui/platform/event.zig");
const keyboard = @import("infrastructure/ui/platform/linux/keyboard.zig");
const protocol = @import("infrastructure/ui/platform/x11/protocol.zig");
const sessions = @import("infrastructure/ui/platform/x11/session.zig");
const Error = sessions.Error;
const Session = sessions.Session;
const wire = @import("infrastructure/ui/platform/x11/wire.zig");

/// The keyboard of the system: the `Keymap` of the Wayland window, made from the server's tables instead of the
/// compositor's keymap. `loadFn` of the keymap is not used.
pub const Layout = struct {
    keymap: keyboard.Keymap,
    /// Builds the layout of the server's tables; false when it cannot.
    mappingFn: *const fn (context: *anyopaque, mapping: core.Mapping) bool,
};

const core = @import("infrastructure/ui/platform/xkb/core.zig");

/// A key released, kept until the next message says whether it is half of a repetition.
const Released = struct { code: u8, time: u32, state: u16 };

/// The last key pressed (not repeated): when, with which modifiers, and whether its repetitions stopped.
const Pressed = struct { time: u32 = 0, state: u16 = 0, stopped: bool = false };

/// The bits of `state` that are modifiers (the rest are the pointer's buttons and the group).
const modifier_bits: u16 = 0xff;

/// What the pointer and the keyboard keep from one event to the next, in the session.
pub const Input = struct {
    /// Buttons pressed and not released yet: the pointer is the app's while one is.
    held: u8 = 0,
    /// The pointer left while a button was held.
    outside: bool = false,
    focused: bool = false,
    /// The layout was made from the server's tables.
    loaded: bool = false,
    /// The keysyms of `GetKeyboardMapping`, kept until the reply of `GetModifierMapping` comes, and how many a key has.
    keysyms: std.ArrayList(u32) = .empty,
    per: u8 = 0,
    released: ?Released = null,
    pressed: Pressed = .{},
};

/// The pixels of a notch of the wheel, in logical pixels.
const notch = 10;

/// The modifiers in the `state` of an event.
pub fn modifiers(state: u16) events.Modifiers {
    return .{
        .shift = state & protocol.state_shift != 0,
        .control = state & protocol.state_control != 0,
        .alt = state & protocol.state_mod1 != 0,
        .super = state & protocol.state_mod4 != 0,
        .caps_lock = state & protocol.state_lock != 0,
    };
}

/// The reply of `GetKeyboardMapping`: its keysyms wait for the modifiers'.
pub fn keysyms(session: *Session, reply: []const u8) Error!void {
    const input = &session.input;
    input.keysyms.clearRetainingCapacity();
    input.per = reply[1];
    const count = @min(@as(usize, wire.read32(reply, 4)), (reply.len - 32) / 4);
    for (0..count) |index| try input.keysyms.append(session.gpa, wire.read32(reply, 32 + index * 4));
}

/// The reply of `GetModifierMapping`: with the keysyms, the layout is made.
pub fn modifierMapping(session: *Session, reply: []const u8) void {
    const layout = session.system.layout orelse return;
    const per = reply[1];
    const tables: core.Mapping = .{
        .first = session.setup.keycodes[0],
        .per = session.input.per,
        .keysyms = session.input.keysyms.items,
        .per_modifier = per,
        .modifiers = reply[32..][0..@min(@as(usize, per) * 8, reply.len - 32)],
    };
    session.input.loaded = layout.mappingFn(layout.keymap.context, tables);
}

/// A key, button, motion, crossing or focus event (`bytes` is the event). The session has already told a release kept
/// (`flushRelease`) unless `kind` is a press.
pub fn on(session: *Session, kind: protocol.Event, bytes: []const u8) Error!void {
    switch (kind) {
        .key_press => try press(session, bytes),
        .key_release => session.input.released = .{ .code = bytes[1], .time = wire.read32(bytes, 4), .state = wire.read16(bytes, 28) },
        .button_press, .button_release => try button(session, bytes, kind == .button_press),
        .motion_notify => try moved(session, bytes),
        .enter_notify => try enter(session, bytes),
        .leave_notify => try leave(session, bytes),
        else => try focus(session, bytes, kind == .focus_in),
    }
}

/// A release kept is a real one: the key goes up.
pub fn flushRelease(session: *Session) Error!void {
    const released = session.input.released orelse return;
    session.input.released = null;
    try key(session, released.code, released.state, .{ false, false });
}

fn press(session: *Session, bytes: []const u8) Error!void {
    const code = bytes[1];
    const time = wire.read32(bytes, 4);
    session.time = time;
    const state = wire.read16(bytes, 28);
    const repeat = if (session.input.released) |released| released.code == code and released.time == time else false;
    if (!repeat) {
        try flushRelease(session);
        session.input.pressed = .{ .time = time, .state = state & modifier_bits };
        return key(session, code, state, .{ true, false });
    }
    session.input.released = null;
    if (!repeats(&session.input.pressed, time, state)) return;
    try key(session, code, state, .{ true, true });
}

/// Whether a repetition at `time` with `state` is told: not before `keyboard.min_delay` after the press, nor once the
/// modifiers changed.
fn repeats(pressed: *Pressed, time: u32, state: u16) bool {
    if (state & modifier_bits != pressed.state) pressed.stopped = true;
    return !pressed.stopped and time -% pressed.time >= keyboard.min_delay;
}

/// `how`: pressed, and a repetition.
fn key(session: *Session, code: u8, state: u16, how: [2]bool) Error!void {
    const layout = session.system.layout orelse return;
    if (!session.input.loaded or code < 8) return;
    const map = layout.keymap;
    const held = map.modifiersFn(map.context, .{ state & 0xff, 0, 0, (state >> 13) & 3 });
    var translated = map.keyFn(map.context, code - 8);
    if (how[0] and !how[1]) {
        if (map.composeFn) |compose| translated = compose(map.context, translated);
    }

    const keysym = @import("infrastructure/ui/platform/linux/keysym.zig");
    const found = keysym.which(translated.sym);
    const event: events.KeyPress = .{ .key = found.key, .codepoint = found.codepoint, .pressed = how[0], .repeat = how[1], .modifiers = held };
    try session.queue.append(session.gpa, .{ .key = event });
    if (!how[0]) return;
    const text = keyboard.typed(translated.text, held) orelse return;
    try session.queue.append(session.gpa, .{ .text = text });
}

fn position(bytes: []const u8) events.Position {
    return .{ .x = wire.readSigned16(bytes, 24), .y = wire.readSigned16(bytes, 26) };
}

fn button(session: *Session, bytes: []const u8, pressed: bool) Error!void {
    session.time = wire.read32(bytes, 4);
    const code = bytes[1];
    const where = position(bytes);
    const state = wire.read16(bytes, 28);
    if (code >= protocol.wheel_up and code <= protocol.wheel_right) {
        if (pressed) try wheel(session, code, where, state);
        return;
    }
    const input = &session.input;
    input.held = if (pressed) input.held +| 1 else input.held -| 1;
    const which: events.MouseButton = switch (code) {
        protocol.button_left => .left,
        protocol.button_middle => .middle,
        protocol.button_right => .right,
        else => .other,
    };
    const event: events.Button = .{ .button = which, .pressed = pressed, .x = where.x, .y = where.y, .modifiers = modifiers(state) };
    try session.queue.append(session.gpa, .{ .button = event });
    if (input.held > 0 or !input.outside) return;
    input.outside = false;
    try session.queue.append(session.gpa, .pointer_leave);
}

/// A notch of the wheel: up and left are negative.
fn wheel(session: *Session, code: u8, where: events.Position, state: u16) Error!void {
    const step: i32 = if (code % 2 == 0) -1 else 1;
    const amount = @divTrunc(step * notch * @as(i32, session.scale) * 64, 120);
    var scroll: events.Scroll = .{ .x = where.x, .y = where.y, .modifiers = modifiers(state) };
    if (code <= 5) {
        scroll.dy = amount;
        scroll.steps_y = step;
    } else {
        scroll.dx = amount;
        scroll.steps_x = step;
    }
    try session.queue.append(session.gpa, .{ .scroll = scroll });
}

fn moved(session: *Session, bytes: []const u8) Error!void {
    try session.queue.append(session.gpa, .{ .pointer_motion = position(bytes) });
}

/// Crossings of a grab (the window manager's) are not the pointer moving.
fn enter(session: *Session, bytes: []const u8) Error!void {
    if (bytes[30] != protocol.crossing_normal) return;
    session.input.outside = false;
    try moved(session, bytes);
}

/// Leaving while a button is held waits for its release: the pointer is the app's until then.
fn leave(session: *Session, bytes: []const u8) Error!void {
    if (bytes[30] != protocol.crossing_normal) return;
    if (session.input.held > 0) {
        session.input.outside = true;
        return;
    }
    try session.queue.append(session.gpa, .pointer_leave);
}

/// The window got or lost the keyboard; a change that is only the pointer's, or no change, is not told.
fn focus(session: *Session, bytes: []const u8, got: bool) Error!void {
    if (bytes[1] == protocol.focus_pointer or session.input.focused == got) return;
    session.input.focused = got;
    try session.queue.append(session.gpa, .{ .focus = got });
}
