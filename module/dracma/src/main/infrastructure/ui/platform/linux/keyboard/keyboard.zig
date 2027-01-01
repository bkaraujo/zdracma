//! The functions of `platform/linux/keyboard`.
const std = @import("std");

const events = @import("infrastructure/ui/platform/event.zig");
const types = @import("infrastructure/ui/platform/linux/keyboard/types.zig");
const Keyboard = types.Keyboard;
const Translated = types.Translated;
const protocol = @import("infrastructure/ui/platform/linux/protocol.zig");
const sessions = @import("infrastructure/ui/platform/linux/session.zig");
const Error = sessions.Error;
const Session = sessions.Session;
const wire = @import("infrastructure/ui/platform/linux/wire.zig");

/// The shortest wait before a key held repeats, whatever the system says: a quick tap is one key.
pub const min_delay: u32 = 200;

pub fn on(session: *Session, opcode: u16, args: *wire.Args) Error!void {
    switch (@as(protocol.Keyboard, @enumFromInt(opcode))) {
        .keymap => try keymap(session, args),
        .enter => {
            session.input_serial = try args.uint();
            _ = try args.uint();
            _ = try args.array();
            try session.queue.append(session.gpa, .{ .focus = true });
        },
        .leave => {
            session.keyboard.repeating = null;
            try session.queue.append(session.gpa, .{ .focus = false });
        },
        .key => try key(session, args),
        .modifiers => try modifiers(session, args),
        .repeat_info => repeatInfo(&session.keyboard, try args.int(), try args.int()),
        _ => {},
    }
}

/// The seat has no keyboard any more: no key nor modifier is held.
pub fn gone(board: *Keyboard) void {
    board.repeating = null;
    board.modifiers = .{};
}

/// The keymap is read by the `Keymap`, which takes the descriptor; without one, or in a format it does not read, the
/// descriptor is closed.
fn keymap(session: *Session, args: *wire.Args) Error!void {
    const format = try args.uint();
    const fd = try args.fd();
    const size = try args.uint();
    const board = &session.keyboard;
    const map = board.keymap orelse return session.system.files.close(fd);
    if (format != protocol.keymap_xkb_v1) return session.system.files.close(fd);
    board.loaded = map.loadFn(map.context, fd, size);
}

fn modifiers(session: *Session, args: *wire.Args) Error!void {
    _ = try args.uint();
    const mask: [4]u32 = .{ try args.uint(), try args.uint(), try args.uint(), try args.uint() };
    const board = &session.keyboard;
    const map = board.keymap orelse return;
    if (!board.loaded) return;
    const held = map.modifiersFn(map.context, mask);
    if (!std.meta.eql(held, board.modifiers)) board.repeating = null;
    board.modifiers = held;
}

fn repeatInfo(board: *Keyboard, rate: i32, delay: i32) void {
    board.rate = @intCast(@max(rate, 0));
    board.delay = @max(@as(u32, @intCast(@max(delay, 0))), min_delay);
    if (board.rate == 0) board.repeating = null;
}

fn key(session: *Session, args: *wire.Args) Error!void {
    session.input_serial = try args.uint();
    _ = try args.uint();
    const code = try args.uint();
    const pressed = try args.uint() == protocol.key_pressed;
    const board = &session.keyboard;
    const map = board.keymap orelse return;
    if (!board.loaded) return;
    var translated = map.keyFn(map.context, code);
    if (pressed) {
        if (map.composeFn) |compose| translated = compose(map.context, translated);
    }
    try emit(session, translated, pressed, false);
    if (!pressed) {
        if (board.code == code) board.repeating = null;
        return;
    }
    if (!translated.repeats or board.rate == 0) return;
    board.repeating = translated;
    board.code = code;
    board.next = null;
}

/// The key for the app and, when pressed, what it types: nothing with Control or Alt (a shortcut) nor for a control
/// character (Enter, Tab, Escape are keys).
fn emit(session: *Session, translated: Translated, pressed: bool, repeat: bool) Error!void {
    const held = session.keyboard.modifiers;

    const keysym = @import("infrastructure/ui/platform/linux/keysym.zig");
    const found = keysym.which(translated.sym);
    const press: events.KeyPress = .{ .key = found.key, .codepoint = found.codepoint, .pressed = pressed, .repeat = repeat, .modifiers = held };
    try session.queue.append(session.gpa, .{ .key = press });
    if (!pressed) return;
    const text = typed(translated.text, held) orelse return;
    try session.queue.append(session.gpa, .{ .text = text });
}

/// What a key pressed with `held` types: nothing with Control or Alt (a shortcut) nor for a control character (Enter,
/// Tab, Escape are keys).
pub fn typed(text: events.Text, held: events.Modifiers) ?events.Text {
    if (text.len == 0 or held.control or held.alt) return null;
    if (text.bytes[0] < 0x20 or text.bytes[0] == 0x7f) return null;
    return text;
}

/// The time is `now`: the key held repeats once if it is due.
pub fn tick(session: *Session, now: i64) Error!void {
    const board = &session.keyboard;
    board.now = now;
    const translated = board.repeating orelse return;
    const due = board.next orelse {
        board.next = now + board.delay;
        return;
    };
    if (now < due) return;
    try emit(session, translated, true, true);
    const interval: i64 = 1000 / board.rate;
    board.next = if (due + interval <= now) now + interval else due + interval;
}

/// When the next repetition is due, null when no key repeats; right away when the wait is still to start.
pub fn deadline(board: *const Keyboard) ?i64 {
    if (board.repeating == null) return null;
    return board.next orelse board.now;
}
