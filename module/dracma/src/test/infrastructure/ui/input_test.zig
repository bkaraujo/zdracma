const std = @import("std");
const equal = std.testing.expectEqual;
const equalStrings = std.testing.expectEqualStrings;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const events = @import("infrastructure/ui/platform/event.zig");
const Event = events.Event;
const keyboard = @import("infrastructure/ui/platform/linux/keyboard.zig");
const wire = @import("infrastructure/ui/platform/linux/wire.zig");
const compositor = @import("support/compositor.zig");
const id = compositor.id;
const fixtures = @import("support/fixture.zig");
const Fixture = fixtures.Fixture;
const click = fixtures.click;
const fixed = fixtures.fixed;
const motion = fixtures.motion;
const input = @import("support/input.zig");

fn none(f: *Fixture) !void {
    try equal(@as(?Event, null), f.session.pop());
}

fn axis(f: *Fixture, which: u32, pixels: i32) !void {
    try f.server.say(&f.session, id.pointer, 4, .{ @as(u32, 1), which, fixed(pixels) });
}

fn notch(f: *Fixture, which: u32, steps: i32) !void {
    try f.server.say(&f.session, id.pointer, 8, .{ which, steps });
}

fn frame(f: *Fixture) !void {
    try f.server.say(&f.session, id.pointer, 5, .{});
}

// Pointer.

test "over the app's area the pointer is the app's, in physical pixels; leaving it is told" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try fixtures.withPointer(&f);
    try f.server.say(&f.session, id.scale, 0, .{@as(u32, 180)});
    _ = f.session.pop();
    try f.server.say(&f.session, id.pointer, 0, .{ @as(u32, 3), @as(u32, id.surface), fixed(100), fixed(100) });
    try equal(Event{ .pointer_motion = .{ .x = 150, .y = 150 } }, f.session.pop().?);
    try motion(&f, 100, 10);
    try equal(@as(Event, .pointer_leave), f.session.pop().?);
    try none(&f);
    try motion(&f, 10, 200);
    _ = f.session.pop();
    try f.server.say(&f.session, id.pointer, 1, .{ @as(u32, 4), @as(u32, id.surface) });
    try equal(@as(Event, .pointer_leave), f.session.pop().?);
    try none(&f);
}

test "the buttons over the app's area are its events, with the modifiers held" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try fixtures.withPointer(&f);
    try keymap(&f);
    try f.server.say(&f.session, id.keyboard, 4, .{ @as(u32, 1), @as(u32, input.mask.control), @as(u32, 0), @as(u32, 0), @as(u32, 0) });
    try motion(&f, 50, 100);
    _ = f.session.pop();
    const codes = [_]u32{ 0x110, 0x111, 0x112, 0x113 };
    const expected = [_]events.MouseButton{ .left, .right, .middle, .other };
    for (codes, expected) |code, button| {
        try click(&f, code, 1);
        const event = f.session.pop().?.button;
        try equal(button, event.button);
        try expect(event.pressed);
        try equal(@as(i32, 50), event.x);
        try equal(@as(i32, 100), event.y);
        try expect(event.modifiers.control);
    }
    try equal(@as(u32, 50), f.session.input_serial);
    try equal(@as(usize, 0), (try f.requests()).len);
}

test "a button held over the app's area keeps the pointer the app's over the bar, until it is released" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try fixtures.withPointer(&f);
    try motion(&f, 50, 100);
    try click(&f, 0x110, 1);
    try click(&f, 0x111, 1);
    while (f.session.pop()) |_| {}
    try motion(&f, 50, 10);
    try equal(Event{ .pointer_motion = .{ .x = 50, .y = 10 } }, f.session.pop().?);
    try click(&f, 0x111, 0);
    try expect(!f.session.pop().?.button.pressed);
    try none(&f);
    try click(&f, 0x110, 0);
    try expect(!f.session.pop().?.button.pressed);
    try equal(@as(Event, .pointer_leave), f.session.pop().?);
    try equal(@as(usize, 0), (try f.requests()).len);
}

test "a click outside the window does nothing" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try fixtures.withPointer(&f);
    try motion(&f, 100, 15);
    try f.server.say(&f.session, id.pointer, 1, .{ @as(u32, 4), @as(u32, id.surface) });
    try click(&f, 0x110, 1);
    while (f.session.pop()) |event| try expect(event != .close);
    try equal(@as(usize, 0), (try f.requests()).len);
}

test "the wheel of a frame comes in one event, with its notches, where the pointer is" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try fixtures.withPointer(&f);
    try motion(&f, 50, 100);
    _ = f.session.pop();
    try frame(&f);
    try none(&f);
    try notch(&f, 0, 1);
    try axis(&f, 0, 15);
    try notch(&f, 1, -1);
    try axis(&f, 1, -10);
    try f.server.say(&f.session, id.pointer, 6, .{@as(u32, 0)});
    try none(&f);
    try frame(&f);
    const scroll = f.session.pop().?.scroll;
    try equal(@as(i32, 15 * 64), scroll.dy);
    try equal(@as(i32, -10 * 64), scroll.dx);
    try equal(@as(i32, 1), scroll.steps_y);
    try equal(@as(i32, -1), scroll.steps_x);
    try equal(@as(i32, 50), scroll.x);
    try equal(@as(i32, 100), scroll.y);
    try frame(&f);
    try none(&f);
}

test "the wheel over the bar is not the app's" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try fixtures.withPointer(&f);
    try motion(&f, 50, 10);
    try axis(&f, 0, 15);
    try frame(&f);
    try none(&f);
    try motion(&f, 50, 100);
    try frame(&f);
    try equal(Event{ .pointer_motion = .{ .x = 50, .y = 100 } }, f.session.pop().?);
    try none(&f);
}

test "a seat before frames gives the wheel at once" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();

    const sessions = @import("infrastructure/ui/platform/linux/session.zig");
    try equal(@as(u32, 0), sessions.seatVersion(&f.session));
    try f.session.start();
    for ([_][]const u8{ "wl_compositor", "wl_shm", "xdg_wm_base" }, 1..) |name, number| try f.server.announce(&f.session, @intCast(number), name);
    try f.server.say(&f.session, id.registry, 0, .{ @as(u32, 4), @as([]const u8, "wl_seat"), @as(u32, 4) });
    try f.server.say(&f.session, id.callback, 0, .{@as(u32, 0)});
    try equal(@as(u32, 4), sessions.seatVersion(&f.session));
    try f.server.say(&f.session, 7, 0, .{@as(u32, 1)});
    // compositor 4, shm 5, wm_base 6, seat 7, surface 8, xdg_surface 9, toplevel 10, pointer 11.
    try f.server.say(&f.session, 11, 2, .{ @as(u32, 1), fixed(50), fixed(100) });
    _ = f.session.pop();
    try f.server.say(&f.session, 11, 4, .{ @as(u32, 1), @as(u32, 0), fixed(3) });
    try equal(@as(i32, 3 * 64), f.session.pop().?.scroll.dy);
}

// Keyboard.

fn keymap(f: *Fixture) !void {
    try f.server.say(&f.session, id.keyboard, 0, .{ @as(u32, 1), wire.Fd{ .fd = 40 }, @as(u32, 4096) });
}

fn key(f: *Fixture, code: u32, pressed: bool) !void {
    try f.server.say(&f.session, id.keyboard, 3, .{ @as(u32, 70), @as(u32, 1), code, @as(u32, @intFromBool(pressed)) });
}

fn mods(f: *Fixture, depressed: u32, locked: u32) !void {
    try f.server.say(&f.session, id.keyboard, 4, .{ @as(u32, 1), depressed, @as(u32, 0), locked, @as(u32, 0) });
}

fn repeatInfo(f: *Fixture, rate: i32, delay: i32) !void {
    try f.server.say(&f.session, id.keyboard, 5, .{ rate, delay });
}

test "the keymap goes to the layout with its descriptor; one it cannot read leaves the keys unread" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try fixtures.withPointer(&f);
    try key(&f, input.code.a, true);
    try none(&f);
    f.layout.accept = false;
    try keymap(&f);
    try equal(@as(i32, 40), f.layout.loaded_fd);
    try equal(@as(u32, 4096), f.layout.loaded_size);
    try key(&f, input.code.a, true);
    try mods(&f, input.mask.shift, 0);
    try none(&f);
    try equal(events.Modifiers{}, f.session.keyboard.modifiers);
    try f.server.say(&f.session, id.keyboard, 0, .{ @as(u32, 0), wire.Fd{ .fd = 41 }, @as(u32, 10) });
    try std.testing.expectEqualSlices(i32, &.{41}, f.files.closed.items);
    try equal(error.MissingFd, f.server.say(&f.session, id.keyboard, 0, .{ @as(u32, 1), @as(u32, 10) }));
}

test "without a keymap the descriptor is closed and the keys are not read" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    f.session.deinit();
    f.session = try .init(gpa, f.memory.source(), input.system(&f.files, null), .{ .title = "t", .app_id = "a" });
    try fixtures.withPointer(&f);
    try keymap(&f);
    try std.testing.expectEqualSlices(i32, &.{40}, f.files.closed.items);
    try mods(&f, input.mask.shift, 0);
    try key(&f, input.code.a, true);
    try none(&f);
}

test "a key is an event, and what it types another; Shift changes it, Control and Alt type nothing" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try fixtures.withPointer(&f);
    try keymap(&f);
    try key(&f, input.code.a, true);
    var press = f.session.pop().?.key;
    try equal(events.Key.character, press.key);
    try equal(@as(u21, 'a'), press.codepoint);
    try expect(press.pressed and !press.repeat);
    try equalStrings("a", f.session.pop().?.text.slice());
    try equal(@as(u32, 70), f.session.input_serial);
    try key(&f, input.code.a, false);
    try expect(!f.session.pop().?.key.pressed);
    try none(&f);
    try mods(&f, input.mask.shift, input.mask.lock);
    try key(&f, input.code.a, true);
    press = f.session.pop().?.key;
    try equal(@as(u21, 'A'), press.codepoint);
    try expect(press.modifiers.shift and press.modifiers.caps_lock and !press.modifiers.super);
    try equalStrings("A", f.session.pop().?.text.slice());
    for ([_]u32{ input.mask.control, input.mask.alt | input.mask.super }) |held| {
        try mods(&f, held, 0);
        try key(&f, input.code.a, true);
        _ = f.session.pop();
        try none(&f);
    }
}

test "a dead key types nothing; the key after it types what both make, and the next one only itself" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try fixtures.withPointer(&f);
    try keymap(&f);
    try key(&f, input.code.dead_tilde, true);
    try expect(f.session.pop().?.key.pressed);
    try key(&f, input.code.dead_tilde, false);
    try expect(!f.session.pop().?.key.pressed);
    try none(&f);
    try key(&f, input.code.a, true);
    try equal(@as(u21, 'a'), f.session.pop().?.key.codepoint);
    try equalStrings("ã", f.session.pop().?.text.slice());
    try key(&f, input.code.a, false);
    _ = f.session.pop();
    try key(&f, input.code.a, true);
    _ = f.session.pop();
    try equalStrings("a", f.session.pop().?.text.slice());
    // A layout without dead keys (no Compose table): the key types what it is.
    f.session.keyboard.keymap.?.composeFn = null;
    try key(&f, input.code.dead_tilde, true);
    _ = f.session.pop();
    try equalStrings("~", f.session.pop().?.text.slice());
}

test "Enter and Escape are keys and type nothing; a key the layout does not know is `other`" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try fixtures.withPointer(&f);
    try keymap(&f);
    try key(&f, input.code.enter, true);
    try equal(events.Key.enter, f.session.pop().?.key.key);
    try key(&f, input.code.escape, true);
    try equal(events.Key.escape, f.session.pop().?.key.key);
    try key(&f, input.code.unknown, true);
    try equal(events.Key.other, f.session.pop().?.key.key);
    try none(&f);
}

test "the window's focus is told to the app; losing it stops the key held" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try fixtures.withPointer(&f);
    try keymap(&f);
    try f.server.say(&f.session, id.keyboard, 1, .{ @as(u32, 12), @as(u32, id.surface), wire.Array{ .bytes = &.{} } });
    try equal(Event{ .focus = true }, f.session.pop().?);
    try equal(@as(u32, 12), f.session.input_serial);
    try key(&f, input.code.a, true);
    while (f.session.pop()) |_| {}
    try expect(f.session.deadline() != null);
    try f.server.say(&f.session, id.keyboard, 2, .{ @as(u32, 13), @as(u32, id.surface) });
    try equal(Event{ .focus = false }, f.session.pop().?);
    try equal(@as(?i64, null), f.session.deadline());
    try f.server.say(&f.session, id.keyboard, 9, .{});
    try none(&f);
}

test "a key held repeats after the delay, counted from the first tick after the press, at the rate, once per tick" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try fixtures.withPointer(&f);
    try keymap(&f);
    try repeatInfo(&f, 25, 600);
    try f.session.tick(1000);
    try equal(@as(?i64, null), f.session.deadline());
    try key(&f, input.code.a, true);
    while (f.session.pop()) |_| {}
    try equal(@as(?i64, 1000), f.session.deadline());
    try f.session.tick(1000);
    try none(&f);
    try equal(@as(?i64, 1600), f.session.deadline());
    try f.session.tick(1599);
    try none(&f);
    try f.session.tick(1600);
    const press = f.session.pop().?.key;
    try expect(press.repeat and press.pressed);
    try equalStrings("a", f.session.pop().?.text.slice());
    try equal(@as(?i64, 1640), f.session.deadline());
    try f.session.tick(1650);
    _ = f.session.pop();
    _ = f.session.pop();
    try equal(@as(?i64, 1680), f.session.deadline());
    try f.session.tick(2000);
    _ = f.session.pop();
    _ = f.session.pop();
    try none(&f);
    try equal(@as(?i64, 2040), f.session.deadline());
    try key(&f, input.code.shift, true);
    try key(&f, input.code.shift, false);
    try equal(@as(?i64, 2040), f.session.deadline());
    try key(&f, input.code.escape, true);
    try equal(@as(?i64, 2040), f.session.deadline());
    try key(&f, input.code.a, false);
    try equal(@as(?i64, null), f.session.deadline());
}

test "a quick tap after a long sleep of the loop is one key: the wait does not count from the old time" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try fixtures.withPointer(&f);
    try keymap(&f);
    try repeatInfo(&f, 33, 500);
    try f.session.tick(1000);
    try key(&f, input.code.a, true);
    try expect(f.session.pop().?.key.pressed);
    _ = f.session.pop();
    for ([_]i64{ 120_000, 120_040, 120_150 }) |now| {
        try f.session.tick(now);
        try none(&f);
    }
    try key(&f, input.code.a, false);
    try expect(!f.session.pop().?.key.pressed);
    try f.session.tick(121_000);
    try none(&f);
    try equal(@as(?i64, null), f.session.deadline());
}

test "the wait before a repetition is never under 200 ms, whatever the system says" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try fixtures.withPointer(&f);
    try keymap(&f);
    try repeatInfo(&f, 40, 30);
    try equal(keyboard.min_delay, f.session.keyboard.delay);
    try key(&f, input.code.a, true);
    while (f.session.pop()) |_| {}
    try f.session.tick(5000);
    try f.session.tick(5199);
    try none(&f);
    try f.session.tick(5200);
    try expect(f.session.pop().?.key.repeat);
}

test "a change of the modifiers stops the key held; the same modifiers told again do not" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try fixtures.withPointer(&f);
    try keymap(&f);
    try mods(&f, input.mask.alt, 0);
    try key(&f, input.code.a, true);
    while (f.session.pop()) |_| {}
    try f.session.tick(0);
    try mods(&f, input.mask.alt, 0);
    try equal(@as(?i64, 600), f.session.deadline());
    try mods(&f, 0, 0);
    try equal(@as(?i64, null), f.session.deadline());
    try f.session.tick(700);
    try none(&f);
}

test "a rate of zero is no repetition, and stops the one going on" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try fixtures.withPointer(&f);
    try keymap(&f);
    try key(&f, input.code.a, true);
    try expect(f.session.deadline() != null);
    try repeatInfo(&f, 0, -5);
    try equal(@as(?i64, null), f.session.deadline());
    try equal(keyboard.min_delay, f.session.keyboard.delay);
    try key(&f, input.code.a, true);
    try equal(@as(?i64, null), f.session.deadline());
}

test "keysyms are the app's keys: by the table, a character by its code point, the rest `other`" {
    const keysym = @import("infrastructure/ui/platform/linux/keysym.zig");
    try equal(keysym.Which{ .key = .backspace }, keysym.which(0xff08));
    try equal(keysym.Which{ .key = .tab }, keysym.which(0xfe20));
    try equal(keysym.Which{ .key = .f12 }, keysym.which(0xffc9));
    try equal(keysym.Which{ .key = .character, .codepoint = ' ' }, keysym.which(0x20));
    try equal(keysym.Which{ .key = .character, .codepoint = 'ç' }, keysym.which(0xe7));
    try equal(keysym.Which{ .key = .character, .codepoint = '€' }, keysym.which(0x010020ac));
    try equal(keysym.Which{ .key = .other }, keysym.which(0x7f));
    try equal(keysym.Which{ .key = .other }, keysym.which(0xfe50));
    try equal(keysym.Which{ .key = .other }, keysym.which(0x01000050));
}
