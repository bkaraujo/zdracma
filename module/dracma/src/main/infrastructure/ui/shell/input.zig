//! The platform's events in the UI's terms: the main button only, key presses only (a release does nothing in the UI),
//! the scroll in whole pixels. What the UI has no use for is null.
const std = @import("std");

const events = @import("infrastructure/ui/platform/event.zig");
const inputs = @import("infrastructure/ui/toolkit/input.zig");

/// What the wheel moved short of a pixel, in 1/64: a slow swipe adds up instead of being lost.
pub const Carry = struct {
    x: i32 = 0,
    y: i32 = 0,
    /// How many times farther than the platform says the wheel moves (Configuração).
    factor: u8 = 1,
    /// What a swipe with Control moved short of a step of the font.
    swiped: i32 = 0,

    /// How far a swipe goes for each step of the font, in 1/64 of a pixel.
    const swipe = 24 * 64;

    /// The whole pixels of `wheel` with what was left before; the rest is kept.
    fn take(self: *Carry, wheel: events.Scroll) ?inputs.Event {
        const x = self.x +| wheel.dx *| self.factor;
        const y = self.y +| wheel.dy *| self.factor;
        self.x = @rem(x, 64);
        self.y = @rem(y, 64);
        const moved: [2]i32 = .{ @divTrunc(x, 64), @divTrunc(y, 64) };
        return if (moved[0] == 0 and moved[1] == 0) null else .{ .scroll = moved };
    }

    /// The steps `wheel` with Control makes the font grow, up is larger: one for each notch, or for each `swipe` of a
    /// touchpad.
    pub fn grown(self: *Carry, wheel: events.Scroll) i32 {
        if (wheel.steps_y != 0) return 0 -| wheel.steps_y;
        const moved = self.swiped -| wheel.dy;
        self.swiped = @rem(moved, swipe);
        return @divTrunc(moved, swipe);
    }
};

/// By reference: a text's bytes stay in `event`, which must outlive the result.
pub fn convert(event: *const events.Event, carry: *Carry) ?inputs.Event {
    return switch (event.*) {
        .pointer_motion => |at| .{ .pointer = .{ at.x, at.y } },
        .pointer_leave => .leave,
        .button => |click| if (click.button == .left) .{ .button = .{ .pressed = click.pressed, .at = .{ click.x, click.y } } } else null,
        .scroll => |wheel| carry.take(wheel),
        .key => |press| if (press.pressed and !alone(press.key) and !again(press)) .{ .key = key(press) } else null,
        .text => |*text| .{ .text = text.slice() },
        .paste => |text| .{ .paste = text },
        .focus => |focused| .{ .focus = focused },
        .configure, .redraw, .close => null,
    };
}

/// A modifier by itself does nothing in the UI: it comes in the keys pressed with it.
fn alone(which: events.Key) bool {
    return switch (which) {
        .shift, .control, .alt, .super, .caps_lock => true,
        else => false,
    };
}

/// F5 held reads the data once, not at each repeat.
fn again(press: events.KeyPress) bool {
    return press.key == .f5 and press.repeat;
}

fn key(press: events.KeyPress) inputs.KeyPress {
    const modifiers: inputs.Modifiers = .{ .shift = press.modifiers.shift, .control = press.modifiers.control, .alt = press.modifiers.alt };
    const space = press.key == .character and press.codepoint == ' ';
    const which: inputs.Key = if (space) .space else std.meta.stringToEnum(inputs.Key, @tagName(press.key)) orelse .other;
    // Caps Lock gives the capital: a shortcut is the same key with it on.
    const locked = modifiers.control and !modifiers.shift and press.codepoint >= 'A' and press.codepoint <= 'Z';
    return .{ .key = which, .codepoint = if (locked) press.codepoint + ('a' - 'A') else press.codepoint, .modifiers = modifiers };
}
