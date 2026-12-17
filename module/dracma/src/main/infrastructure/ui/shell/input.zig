//! The platform's events in the UI's terms: the main button only, key presses only (a release does nothing in the UI),
//! the scroll in whole pixels. What the UI has no use for is null.
const std = @import("std");

const events = @import("infrastructure/ui/platform/event.zig");
const inputs = @import("infrastructure/ui/toolkit/input.zig");

/// By reference: a text's bytes stay in `event`, which must outlive the result.
pub fn convert(event: *const events.Event) ?inputs.Event {
    return switch (event.*) {
        .pointer_motion => |at| .{ .pointer = .{ at.x, at.y } },
        .pointer_leave => .leave,
        .button => |click| if (click.button == .left) .{ .button = .{ .pressed = click.pressed, .at = .{ click.x, click.y } } } else null,
        .scroll => |wheel| .{ .scroll = .{ @divTrunc(wheel.dx, 64), @divTrunc(wheel.dy, 64) } },
        .key => |press| if (press.pressed) .{ .key = key(press) } else null,
        .text => |*text| .{ .text = text.slice() },
        .paste => |text| .{ .paste = text },
        .focus => |focused| .{ .focus = focused },
        .configure, .redraw, .close => null,
    };
}

fn key(press: events.KeyPress) inputs.KeyPress {
    const modifiers: inputs.Modifiers = .{ .shift = press.modifiers.shift, .control = press.modifiers.control, .alt = press.modifiers.alt };
    const space = press.key == .character and press.codepoint == ' ';
    const which: inputs.Key = if (space) .space else std.meta.stringToEnum(inputs.Key, @tagName(press.key)) orelse .other;
    return .{ .key = which, .codepoint = press.codepoint, .modifiers = modifiers };
}
