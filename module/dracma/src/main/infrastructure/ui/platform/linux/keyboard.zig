//! The `wl_keyboard` of the session: keys as the system's layout makes them (`platform/xkb`, behind `Keymap`), the
//! modifiers held, the focus of the window, and the repetition of a held key. There is no clock here: the driver
//! says the time (`tick`, in milliseconds of a clock of its own) and asks when the next repetition is due (`deadline`).
//! The wait before the first repetition counts from the first `tick` after the press, never from an older time: the
//! loop may have slept for minutes before the press came, and a wait counted from then is already over.
const std = @import("std");

const events = @import("infrastructure/ui/platform/event.zig");
const protocol = @import("infrastructure/ui/platform/linux/protocol.zig");
const sessions = @import("infrastructure/ui/platform/linux/session.zig");
const Error = sessions.Error;
const Session = sessions.Session;
const wire = @import("infrastructure/ui/platform/linux/wire.zig");

/// A key in the layout, with the modifiers in effect: its keysym, what it types, and whether it repeats when held.
pub const Translated = struct { sym: u32 = 0, text: events.Text = .{}, repeats: bool = false };

/// What turns key codes into keys: `xkb/layout.zig` in the program, a fake in the tests.
pub const Keymap = struct {
    context: *anyopaque,
    /// The keymap the compositor sent, `size` bytes of `fd`, which it takes (and closes). False when it cannot be read.
    loadFn: *const fn (context: *anyopaque, fd: i32, size: u32) bool,
    /// The modifiers as `wl_keyboard.modifiers` says them; the ones in effect.
    modifiersFn: *const fn (context: *anyopaque, mask: [4]u32) events.Modifiers,
    /// A key by its Linux input code, as `wl_keyboard.key` has it.
    keyFn: *const fn (context: *anyopaque, code: u32) Translated,
    /// A key pressed (not a repetition), through the dead keys and the Compose sequences, when the keymap has them.
    composeFn: ?*const fn (context: *anyopaque, translated: Translated) Translated = null,
};

/// The shortest wait before a key held repeats, whatever the system says: a quick tap is one key.
pub const min_delay: u32 = 200;

/// The keyboard of the session: the layout, the modifiers in effect and the key that repeats.
pub const Keyboard = struct {
    /// Null where there is none (some tests): then the keys are not read.
    keymap: ?Keymap = null,
    /// The compositor's keymap was read.
    loaded: bool = false,
    modifiers: events.Modifiers = .{},
    /// Repetitions per second (0 is none) and the wait before the first, in milliseconds (never under `min_delay`).
    rate: u32 = 25,
    delay: u32 = 600,
    /// The key held that repeats, its code, and when it repeats next: null until the first `tick` after the press.
    repeating: ?Translated = null,
    code: u32 = 0,
    next: ?i64 = null,
    /// The time the driver last said.
    now: i64 = 0,
};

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
