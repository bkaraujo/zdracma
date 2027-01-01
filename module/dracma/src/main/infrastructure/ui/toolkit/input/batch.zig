//! The methods of `Batch`.
const std = @import("std");

const types = @import("infrastructure/ui/toolkit/input/types.zig");
const Batch = types.Batch;
const Event = types.Event;
const KeyPress = types.KeyPress;

/// Whether `event` goes in this pass; the first one always does.
pub fn fits(self: *Batch, event: Event) bool {
    if (self.closed) {
        defer self.space = false;
        return self.space and event == .text and std.mem.eql(u8, event.text, " ");
    }
    switch (event) {
        .pointer, .leave, .scroll, .focus => {},
        .button => |button| {
            if (self.typed) return false;
            self.clicked = true;
            self.closed = !button.pressed;
        },
        .key => |press| return key(self, press),
        .text => {
            if (self.clicked) return false;
            self.typed = true;
        },
        .paste => {
            if (self.clicked) return false;
            self.closed = true;
        },
    }
    return true;
}

/// A key that only types goes with what is typed; any other goes alone.
fn key(self: *Batch, press: KeyPress) bool {
    if (self.clicked) return false;
    if (press.key == .character and !press.modifiers.control and !press.modifiers.alt) {
        self.typed = true;
        return true;
    }
    if (self.typed) return false;
    self.closed = true;
    self.space = press.key == .space;
    return true;
}
