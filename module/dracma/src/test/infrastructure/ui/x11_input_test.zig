const std = @import("std");
const equal = std.testing.expectEqual;
const equalSlices = std.testing.expectEqualSlices;
const equalStrings = std.testing.expectEqualStrings;
const expect = std.testing.expect;

const events = @import("infrastructure/ui/platform/event.zig");
const protocol = @import("infrastructure/ui/platform/x11/protocol.zig");
const xserver = @import("support/xserver.zig");
const Fixture = xserver.Fixture;
const get32 = xserver.get32;
const key = xserver.key;
const op = xserver.op;
const put16 = xserver.put16;
const put32 = xserver.put32;

fn ready(f: *Fixture) !void {
    f.init();
    try f.boot();
    _ = try f.drain();
}

fn keyEvent(kind: protocol.Event, code: u8, time: u32, state: u16) [32]u8 {
    var bytes = xserver.event(kind);
    bytes[1] = code;
    put32(&bytes, 4, time);
    put16(&bytes, 28, state);
    return bytes;
}

fn pointer(kind: protocol.Event, detail: u8, x: i16, y: i16, state: u16) [32]u8 {
    var bytes = xserver.event(kind);
    bytes[1] = detail;
    put32(&bytes, 4, 500);
    put16(&bytes, 24, @bitCast(x));
    put16(&bytes, 26, @bitCast(y));
    put16(&bytes, 28, state);
    return bytes;
}

fn crossing(kind: protocol.Event, mode: u8) [32]u8 {
    var bytes = pointer(kind, 0, 7, 8, 0);
    bytes[30] = mode;
    return bytes;
}

test "a key types its text through the layout; with Shift it is the capital; with Control only the key" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    try f.feed(&keyEvent(.key_press, key.a, 10, 0));
    const typed = try f.drain();
    try equal(@as(usize, 2), typed.len);
    try equal(true, typed[0].key.pressed);
    try equalStrings("a", typed[1].text.slice());
    try equal(@as(u32, 10), f.session.time);
    try f.feed(&keyEvent(.key_press, key.a, 11, protocol.state_shift));
    try equalStrings("A", (try f.drain())[1].text.slice());
    try f.feed(&keyEvent(.key_press, key.a, 12, protocol.state_control | protocol.state_lock));
    const shortcut = try f.drain();
    try equal(@as(usize, 1), shortcut.len);
    try expect(shortcut[0].key.modifiers.control);
    try expect(shortcut[0].key.modifiers.caps_lock);
    try f.feed(&keyEvent(.key_press, key.enter, 13, 0));
    try equal(@as(usize, 1), (try f.drain()).len);
}

test "a dead key types nothing; the key after it types what both make" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    try f.feed(&keyEvent(.key_press, key.dead_tilde, 10, 0));
    const dead = try f.drain();
    try equal(@as(usize, 1), dead.len);
    try expect(dead[0].key.pressed);
    try f.feed(&keyEvent(.key_press, key.a, 20, 0));
    const typed = try f.drain();
    try equal(@as(usize, 2), typed.len);
    try equalStrings("ã", typed[1].text.slice());
    // A layout without dead keys (no Compose table): the key types what it is.
    f.session.system.layout.?.keymap.composeFn = null;
    try f.feed(&keyEvent(.key_press, key.dead_tilde, 30, 0));
    try equalStrings("~", (try f.drain())[1].text.slice());
}

test "a release at the end of what came is a release; a release and a press at once are a repetition" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    try f.feed(&keyEvent(.key_press, key.a, 10, 0));
    _ = try f.drain();
    try f.feed(&(keyEvent(.key_release, key.a, 610, 0) ++ keyEvent(.key_press, key.a, 610, 0)));
    const repeated = try f.drain();
    try equal(@as(usize, 2), repeated.len);
    try expect(repeated[0].key.pressed and repeated[0].key.repeat);
    try f.feed(&keyEvent(.key_release, key.a, 630, 0));
    const released = try f.drain();
    try equal(@as(usize, 1), released.len);
    try expect(!released[0].key.pressed);
}

test "a repetition sooner than 200 ms after the press is not told: a quick tap is one key" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    try f.feed(&keyEvent(.key_press, key.a, 1000, 0));
    try equal(@as(usize, 2), (try f.drain()).len);
    try f.feed(&(keyEvent(.key_release, key.a, 1050, 0) ++ keyEvent(.key_press, key.a, 1050, 0)));
    try equal(@as(usize, 0), (try f.drain()).len);
    try f.feed(&(keyEvent(.key_release, key.a, 1199, 0) ++ keyEvent(.key_press, key.a, 1199, 0)));
    try equal(@as(usize, 0), (try f.drain()).len);
    try f.feed(&(keyEvent(.key_release, key.a, 1200, 0) ++ keyEvent(.key_press, key.a, 1200, 0)));
    try expect((try f.drain())[0].key.repeat);
    try f.feed(&keyEvent(.key_release, key.a, 1210, 0));
    try expect(!(try f.drain())[0].key.pressed);
}

test "a repetition with other modifiers than the press stops the key held until the next press" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    const alt = protocol.state_mod1;
    try f.feed(&keyEvent(.key_press, key.a, 1000, alt | (1 << 8)));
    try equal(@as(usize, 1), (try f.drain()).len);
    try f.feed(&(keyEvent(.key_release, key.a, 1700, alt) ++ keyEvent(.key_press, key.a, 1700, alt)));
    try expect((try f.drain())[0].key.modifiers.alt);
    try f.feed(&(keyEvent(.key_release, key.a, 1740, alt) ++ keyEvent(.key_press, key.a, 1740, 0)));
    try equal(@as(usize, 0), (try f.drain()).len);
    try f.feed(&(keyEvent(.key_release, key.a, 1780, alt) ++ keyEvent(.key_press, key.a, 1780, alt)));
    try equal(@as(usize, 0), (try f.drain()).len);
    try f.feed(&(keyEvent(.key_release, key.a, 1800, 0) ++ keyEvent(.key_press, key.a, 2500, 0)));
    const again = try f.drain();
    try expect(!again[0].key.pressed);
    try expect(again[1].key.pressed and !again[1].key.repeat);
}

test "a release then a press of another time or key are both told; any other event tells a release first" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    try f.feed(&(keyEvent(.key_release, key.a, 20, 0) ++ keyEvent(.key_press, key.a, 21, 0)));
    const two = try f.drain();
    try expect(!two[0].key.pressed);
    try expect(two[1].key.pressed and !two[1].key.repeat);
    try f.feed(&(keyEvent(.key_release, key.a, 30, 0) ++ keyEvent(.key_press, key.escape, 30, 0)));
    try expect(!(try f.drain())[0].key.pressed);
    try f.feed(&(keyEvent(.key_release, key.escape, 40, 0) ++ pointer(.motion_notify, 0, 1, 2, 0)));
    const moved = try f.drain();
    try expect(!moved[0].key.pressed);
    try equal(events.Position{ .x = 1, .y = 2 }, moved[1].pointer_motion);
}

test "no key before the layout is made, nor for the codes under 8" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    f.keys.accept = false;
    try f.boot();
    _ = try f.drain();
    try f.feed(&keyEvent(.key_press, key.a, 10, 0));
    try equal(@as(usize, 0), (try f.drain()).len);
    f.session.input.loaded = true;
    try f.feed(&keyEvent(.key_press, 3, 10, 0));
    try equal(@as(usize, 0), (try f.drain()).len);
}

test "buttons and motion are the app's, in the window's pixels, with the modifiers" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    const codes = [_]u8{ protocol.button_left, protocol.button_middle, protocol.button_right, 8 };
    const which = [_]events.MouseButton{ .left, .middle, .right, .other };
    for (codes, which) |code, expected| {
        try f.feed(&pointer(.button_press, code, -3, 40, protocol.state_shift | protocol.state_mod1 | protocol.state_mod4));
        const pressed = (try f.drain())[0].button;
        try equal(expected, pressed.button);
        try equal(@as(i32, -3), pressed.x);
        try expect(pressed.modifiers.shift and pressed.modifiers.alt and pressed.modifiers.super);
        try f.feed(&pointer(.button_release, code, 0, 0, 0));
        try expect(!(try f.drain())[0].button.pressed);
    }
    try f.feed(&pointer(.button_release, protocol.button_left, 0, 0, 0));
    try equal(@as(u8, 0), f.session.input.held);
}

test "a notch of the wheel scrolls ten pixels at the desktop's scale; up and left are negative; releases are nothing" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    f.answers.resources = "Xft.dpi: 192";
    try f.boot();
    _ = try f.drain();
    const expected = [_][4]i32{ .{ 0, -1280, 0, -1 }, .{ 0, 1280, 0, 1 }, .{ -1280, 0, -1, 0 }, .{ 1280, 0, 1, 0 } };
    for (4..8, expected) |code, values| {
        try f.feed(&pointer(.button_press, @intCast(code), 5, 6, protocol.state_control));
        const scroll = (try f.drain())[0].scroll;
        try equal(values, [4]i32{ scroll.dx, scroll.dy, scroll.steps_x, scroll.steps_y });
        try expect(scroll.modifiers.control);
        try f.feed(&pointer(.button_release, @intCast(code), 5, 6, 0));
        try equal(@as(usize, 0), (try f.drain()).len);
    }
}

test "leaving with a button held waits for its release; crossings of the window manager's grabs are not moves" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    try f.feed(&crossing(.enter_notify, protocol.crossing_normal));
    try equal(events.Position{ .x = 7, .y = 8 }, (try f.drain())[0].pointer_motion);
    try f.feed(&crossing(.enter_notify, 1));
    try f.feed(&crossing(.leave_notify, 2));
    try equal(@as(usize, 0), (try f.drain()).len);
    try f.feed(&pointer(.button_press, protocol.button_left, 1, 1, 0));
    try f.feed(&crossing(.leave_notify, protocol.crossing_normal));
    try equal(@as(usize, 1), (try f.drain()).len);
    try f.feed(&pointer(.button_release, protocol.button_left, 1, 1, 0));
    const released = try f.drain();
    try equal(@as(usize, 2), released.len);
    try equal(@as(events.Event, .pointer_leave), released[1]);
    try f.feed(&crossing(.leave_notify, protocol.crossing_normal));
    try equal(@as(events.Event, .pointer_leave), (try f.drain())[0]);
    try f.feed(&pointer(.button_press, protocol.button_left, 1, 1, 0));
    try f.feed(&crossing(.leave_notify, protocol.crossing_normal));
    try f.feed(&crossing(.enter_notify, protocol.crossing_normal));
    try f.feed(&pointer(.button_release, protocol.button_left, 1, 1, 0));
    try equal(@as(usize, 3), (try f.drain()).len);
}

test "the keyboard's focus is told when it changes, not for the pointer's" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    const in = xserver.event(.focus_in);
    try f.feed(&in);
    try f.feed(&in);
    var out = xserver.event(.focus_out);
    out[1] = protocol.focus_pointer;
    try f.feed(&out);
    out[1] = 0;
    try f.feed(&out);
    const told = try f.drain();
    try equal(@as(usize, 2), told.len);
    try expect(told[0].focus and !told[1].focus);

    const inputs = @import("infrastructure/ui/platform/x11/input.zig");
    try equal(events.Modifiers{}, inputs.modifiers(0));
}

fn request(f: *Fixture, target: u32, property: u32, selection: u32) !void {
    var bytes = xserver.event(.selection_request);
    put32(&bytes, 4, 77);
    put32(&bytes, 12, 0x900);
    put32(&bytes, 16, selection);
    put32(&bytes, 20, target);
    put32(&bytes, 24, property);
    try f.feed(&bytes);
}

/// The property of the `SelectionNotify` sent, and the requests before it.
fn answered(f: *Fixture) !struct { property: u32, before: []const xserver.Request } {
    const sent = try f.requests();
    const last = sent[sent.len - 1];
    try equal(op(.send_event), last.opcode);
    try equal(@as(u8, @intFromEnum(protocol.Event.selection_notify)), last.bytes[12]);
    try equal(@as(u32, 77), get32(last.bytes, 16));
    return .{ .property = get32(last.bytes, 32), .before = sent[0 .. sent.len - 1] };
}

test "copying takes the clipboard; who asks gets the list of types or the text, written in its property" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    try f.feed(&pointer(.button_press, protocol.button_left, 1, 1, 0));
    try expect(try f.session.copy("olá"));
    const owner = (try f.requests())[0];
    try equal(op(.set_selection_owner), owner.opcode);
    try equal(@as(u32, 500), get32(owner.bytes, 12));
    const clipboard = xserver.atomOf(.clipboard);
    try request(&f, xserver.atomOf(.targets), 0x50, clipboard);
    const targets = try answered(&f);
    try equal(@as(u32, 0x50), targets.property);
    try equal(@as(u32, protocol.atom_atom), get32(targets.before[0].bytes, 12));
    try equal(@as(u32, 5), get32(targets.before[0].bytes, 20));
    try request(&f, xserver.atomOf(.utf8_string), protocol.atom_none, clipboard);
    const text = try answered(&f);
    try equal(xserver.atomOf(.utf8_string), text.property);
    try equalStrings("olá", text.before[0].bytes[24..28]);
    try request(&f, xserver.atomOf(.text), 0x51, clipboard);
    try equal(xserver.atomOf(.utf8_string), get32((try answered(&f)).before[0].bytes, 12));
}

test "an unknown type, another selection, or no text of the window's own gets nothing" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    const clipboard = xserver.atomOf(.clipboard);
    try request(&f, protocol.atom_string, 0x50, clipboard);
    try equal(@as(u32, protocol.atom_none), (try answered(&f)).property);
    _ = try f.session.copy("x");
    _ = try f.requests();
    try request(&f, 0x999, 0x50, clipboard);
    try equal(@as(u32, protocol.atom_none), (try answered(&f)).property);
    try request(&f, protocol.atom_string, 0x50, 1);
    try equal(@as(u32, protocol.atom_none), (try answered(&f)).property);
    var other = xserver.event(.selection_clear);
    put32(&other, 12, 1);
    try f.feed(&other);
    try expect(f.session.clipboard.owner);
    var clear = xserver.event(.selection_clear);
    put32(&clear, 12, clipboard);
    try f.feed(&clear);
    try expect(!f.session.clipboard.owner);
    try request(&f, protocol.atom_string, 0x50, clipboard);
    try equal(@as(u32, protocol.atom_none), (try answered(&f)).property);
}

test "a text too long for a request is refused" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    f.answers.screens.max_request = 100;
    try f.boot();
    const long: [1000]u8 = @splat('x');
    _ = try f.session.copy(&long);
    _ = try f.requests();
    try request(&f, xserver.atomOf(.utf8_string), 0x50, xserver.atomOf(.clipboard));
    const refused = try answered(&f);
    try equal(@as(u32, protocol.atom_none), refused.property);
    try equal(@as(usize, 0), refused.before.len);
}

fn notify(f: *Fixture, property: u32) !void {
    var bytes = xserver.event(.selection_notify);
    put32(&bytes, 20, property);
    try f.feed(&bytes);
}

test "pasting asks the owner, once; the text comes from this window's property" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    try notify(&f, xserver.atomOf(.paste));
    try equal(@as(usize, 0), (try f.requests()).len);
    try f.session.paste();
    try f.session.paste();
    const asked = try f.requests();
    try equal(@as(usize, 1), asked.len);
    try equal(op(.convert_selection), asked[0].opcode);
    try equal(xserver.atomOf(.paste), get32(asked[0].bytes, 16));
    try notify(&f, xserver.atomOf(.paste));
    const read = (try f.requests())[0];
    try equal(op(.get_property), read.opcode);
    try equal(@as(u8, 1), read.detail);
    const sequence = f.session.pending.items[0].sequence;
    try f.feed(try xserver.propertyReply(f.arena.allocator(), sequence, xserver.atomOf(.utf8_string), 8, "olá"));
    try equalStrings("olá", f.session.pop().?.paste);
}

test "nothing to paste, a text that comes in parts or a property that cannot be read paste nothing" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    try f.session.paste();
    try notify(&f, protocol.atom_none);
    try equalStrings("", f.session.pop().?.paste);
    try f.session.paste();
    try notify(&f, xserver.atomOf(.paste));
    var sequence = f.session.pending.items[0].sequence;
    try f.feed(try xserver.propertyReply(f.arena.allocator(), sequence, xserver.atomOf(.incr), 32, &.{ 0, 1, 0, 0 }));
    try equalStrings("", f.session.pop().?.paste);
    try f.session.paste();
    try notify(&f, xserver.atomOf(.paste));
    sequence = f.session.pending.items[0].sequence;
    try f.feed(&xserver.failure(9, sequence, op(.get_property)));
    try equalStrings("", f.session.pop().?.paste);
    try equal(@as(?[2]u8, null), f.session.failure);
}

test "a paste the owner does not answer is given up, and the next one is asked" {
    const patience = @import("infrastructure/ui/platform/linux/clipboard.zig").patience_ms;
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    try f.session.tick(500);
    try equal(@as(?i64, null), f.session.deadline());
    try f.session.paste();
    try equal(@as(?i64, 500), f.session.deadline());
    try f.session.tick(1_000);
    try notify(&f, xserver.atomOf(.paste));
    const sequence = f.session.pending.items[0].sequence;
    try f.session.tick(1_001);
    try equal(@as(?i64, 1_000 + patience), f.session.deadline());
    try f.session.tick(1_000 + patience);
    try equalStrings("", f.session.pop().?.paste);
    // Its answer, too late, is no paste.
    try f.feed(try xserver.propertyReply(f.arena.allocator(), sequence, xserver.atomOf(.utf8_string), 8, "tarde"));
    try expect(f.session.pop() == null);
    _ = try f.requests();
    try f.session.paste();
    try equal(@as(usize, 1), (try f.requests()).len);
}
