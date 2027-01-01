//! The functions of `toolkit/input`; the types name the ones that are their methods.
const std = @import("std");

const Id = @import("infrastructure/ui/toolkit/id.zig").Id;
const types = @import("infrastructure/ui/toolkit/input/types.zig");
const Event = types.Event;
const Frame = types.Frame;
const Key = types.Key;
const Modifiers = types.Modifiers;

pub fn deinit(self: *Frame, gpa: std.mem.Allocator) void {
    self.keys.deinit(gpa);
    self.text.deinit(gpa);
    self.paste.deinit(gpa);
}

/// The person changed what a screen holds.
pub fn edited(self: *Frame) void {
    self.edits +%= 1;
}

pub fn add(self: *Frame, gpa: std.mem.Allocator, event: Event) !void {
    switch (event) {
        .pointer => |at| self.pointer = at,
        .leave => self.pointer = null,
        .button => |button| click(self, button.pressed, button.at),
        .scroll => |by| self.scroll = .{ self.scroll[0] +| by[0], self.scroll[1] +| by[1] },
        .key => |press| try self.keys.append(gpa, press),
        .text => |text| try self.text.appendSlice(gpa, text),
        .paste => |text| try pastedText(self, gpa, text),
        .focus => |focused| self.focused = focused,
    }
}

fn click(self: *Frame, pressed: bool, at: [2]i32) void {
    self.pointer = at;
    self.down = pressed;
    if (!pressed) {
        self.released = true;
        return;
    }
    if (!self.pressed) self.press_at = at;
    self.pressed = true;
}

fn pastedText(self: *Frame, gpa: std.mem.Allocator, text: []const u8) !void {
    self.paste.clearRetainingCapacity();
    try self.paste.appendSlice(gpa, text);
    self.pasted = true;
}

/// Did the user do something that may change what is shown (a press, a key, text, a scroll, a paste)?
pub fn acted(self: *const Frame) bool {
    const moved = self.scroll[0] != 0 or self.scroll[1] != 0;
    return self.pressed or self.released or moved or self.keys.items.len > 0 or self.text.items.len > 0 or self.pasted;
}

/// Ready for the next frame: the pointer and the button held stay.
pub fn next(self: *Frame) void {
    self.pressed = false;
    self.released = false;
    self.press_at = null;
    self.scroll = .{ 0, 0 };
    self.keys.clearRetainingCapacity();
    self.text.clearRetainingCapacity();
    self.pasted = false;
}

/// The clipboard's text that came, taken by the part with the keyboard, `focus`; null when none did, or when the one
/// that asked for it has the keyboard no more.
pub fn takePaste(self: *Frame, focus: Id) ?[]const u8 {
    if (!self.pasted) return null;
    self.pasted = false;
    const asker = self.asker orelse focus;
    self.asker = null;
    return if (asker == focus) self.paste.items else null;
}

/// Was `key` pressed (and not yet taken by a part of the screen)?
pub fn take(self: *Frame, key: Key, modifiers: Modifiers) bool {
    for (self.keys.items, 0..) |press, index| {
        if (press.key == key and std.meta.eql(press.modifiers, modifiers)) {
            _ = self.keys.orderedRemove(index);
            return true;
        }
    }
    return false;
}

/// Whether `event` only says where the pointer is.
pub fn moves(event: Event) bool {
    return event == .pointer or event == .leave;
}
