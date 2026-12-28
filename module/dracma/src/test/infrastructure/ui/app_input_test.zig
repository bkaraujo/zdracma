const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const events = @import("infrastructure/ui/platform/event.zig");
const converts = @import("infrastructure/ui/shell/input.zig");
const inputs = @import("infrastructure/ui/toolkit/input.zig");

fn convert(event: events.Event) ?inputs.Event {
    var carry: converts.Carry = .{};
    return converts.convert(&event, &carry);
}

test "the pointer, the main button and the wheel in the UI's terms" {
    try equal(inputs.Event{ .pointer = .{ 3, 4 } }, convert(.{ .pointer_motion = .{ .x = 3, .y = 4 } }).?);
    try equal(inputs.Event.leave, convert(.pointer_leave).?);
    const press: events.Button = .{ .button = .left, .pressed = true, .x = 5, .y = 6, .modifiers = .{} };
    try equal(inputs.Event{ .button = .{ .pressed = true, .at = .{ 5, 6 } } }, convert(.{ .button = press }).?);
    var right = press;
    right.button = .right;
    try expect(convert(.{ .button = right }) == null);
    try equal(inputs.Event{ .scroll = .{ 1, -2 } }, convert(.{ .scroll = .{ .dx = 100, .dy = -130 } }).?);
}

test "key presses only, the space as its own key, the rest by name or other" {
    try expect(convert(.{ .key = .{ .key = .tab, .pressed = false } }) == null);
    const tab = convert(.{ .key = .{ .key = .tab, .pressed = true, .modifiers = .{ .shift = true, .alt = true } } }).?;
    try equal(inputs.KeyPress{ .key = .tab, .codepoint = 0, .modifiers = .{ .shift = true, .alt = true } }, tab.key);
    const space = convert(.{ .key = .{ .key = .character, .codepoint = ' ', .pressed = true, .modifiers = .{ .control = true } } }).?;
    try equal(inputs.Key.space, space.key.key);
    try expect(space.key.modifiers.control);
    try equal(inputs.Key.character, convert(.{ .key = .{ .key = .character, .codepoint = 'a', .pressed = true } }).?.key.key);
    try equal(inputs.Key.other, convert(.{ .key = .{ .key = .f1, .pressed = true } }).?.key.key);
}

test "a shortcut is the same with Caps Lock on; with Shift the capital stays" {
    for ([_]struct { bool, u21 }{ .{ false, 'v' }, .{ true, 'V' } }) |case| {
        const modifiers: events.Modifiers = .{ .control = true, .shift = case[0] };
        const sent = convert(.{ .key = .{ .key = .character, .codepoint = 'V', .pressed = true, .modifiers = modifiers } }).?;
        try equal(case[1], sent.key.codepoint);
    }
}

test "text, paste and focus pass; the window's own events do not" {
    var text: events.Text = .{};
    @memcpy(text.bytes[0..2], "ab");
    text.len = 2;
    const event: events.Event = .{ .text = text };
    var carry: converts.Carry = .{};
    try std.testing.expectEqualStrings("ab", converts.convert(&event, &carry).?.text);
    try std.testing.expectEqualStrings("xy", convert(.{ .paste = "xy" }).?.paste);
    try equal(inputs.Event{ .focus = false }, convert(.{ .focus = false }).?);
    try expect(convert(.close) == null);
    try expect(convert(.redraw) == null);
    try expect(convert(.{ .configure = .{ .width = 1, .height = 1, .scale = 120, .client_decoration = true } }) == null);
}

test "a slow swipe adds up to whole pixels, and back" {
    var carry: converts.Carry = .{};
    const up: events.Event = .{ .scroll = .{ .dx = -20, .dy = 40 } };
    try expect(converts.convert(&up, &carry) == null);
    try equal(inputs.Event{ .scroll = .{ 0, 1 } }, converts.convert(&up, &carry).?);
    try expect(converts.convert(&up, &carry) == null);
    try equal(inputs.Event{ .scroll = .{ -1, 1 } }, converts.convert(&up, &carry).?);
    const down: events.Event = .{ .scroll = .{ .dy = -96 } };
    try equal(inputs.Event{ .scroll = .{ 0, -1 } }, converts.convert(&down, &carry).?);
}

test "a modifier pressed by itself asks for no pass" {
    for ([_]events.Key{ .shift, .control, .alt, .super, .caps_lock }) |which| {
        try expect(convert(.{ .key = .{ .key = which, .pressed = true } }) == null);
    }
}

test "the factor multiplies what the wheel moves, both ways" {
    var carry: converts.Carry = .{ .factor = 5 };
    const turn: events.Event = .{ .scroll = .{ .dx = 640, .dy = -640 } };
    try equal(inputs.Event{ .scroll = .{ 50, -50 } }, converts.convert(&turn, &carry).?);
}

test "with Control, a notch is a step of the font, up is larger; a swipe adds up to one" {
    var carry: converts.Carry = .{};
    try equal(@as(i32, 1), carry.grown(.{ .dy = -640, .steps_y = -1 }));
    try equal(@as(i32, -2), carry.grown(.{ .dy = 1280, .steps_y = 2 }));
    try equal(@as(i32, 0), carry.grown(.{ .dy = -20 * 64 }));
    try equal(@as(i32, 1), carry.grown(.{ .dy = -4 * 64 }));
    try equal(@as(i32, -1), carry.grown(.{ .dy = 24 * 64 }));
}
