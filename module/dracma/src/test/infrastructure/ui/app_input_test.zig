const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const events = @import("infrastructure/ui/platform/event.zig");
const converts = @import("infrastructure/ui/shell/input.zig");
const inputs = @import("infrastructure/ui/toolkit/input.zig");

fn convert(event: events.Event) ?inputs.Event {
    return converts.convert(&event);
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

test "text, paste and focus pass; the window's own events do not" {
    var text: events.Text = .{};
    @memcpy(text.bytes[0..2], "ab");
    text.len = 2;
    const event: events.Event = .{ .text = text };
    try std.testing.expectEqualStrings("ab", converts.convert(&event).?.text);
    try std.testing.expectEqualStrings("xy", convert(.{ .paste = "xy" }).?.paste);
    try equal(inputs.Event{ .focus = false }, convert(.{ .focus = false }).?);
    try expect(convert(.close) == null);
    try expect(convert(.redraw) == null);
    try expect(convert(.{ .configure = .{ .width = 1, .height = 1, .scale = 120, .client_decoration = true } }) == null);
}
