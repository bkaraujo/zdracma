//! What the UI is told of the user, in its own types: the app turns the platform's events into these (the UI does not
//! know the platform). Positions are physical pixels of the window.
const std = @import("std");

pub const Key = enum {
    tab,
    enter,
    space,
    escape,
    backspace,
    delete,
    left,
    right,
    up,
    down,
    home,
    end,
    page_up,
    page_down,
    /// One that types `codepoint` (with Control, a shortcut such as Control+C).
    character,
    other,
};

pub const Modifiers = struct { shift: bool = false, control: bool = false, alt: bool = false };

pub const KeyPress = struct { key: Key, codepoint: u21 = 0, modifiers: Modifiers = .{} };

pub const Event = union(enum) {
    pointer: [2]i32,
    /// The pointer left the app's area.
    leave,
    /// The main button (the others are not used by the UI).
    button: struct { pressed: bool, at: [2]i32 },
    /// Pixels to move the content, positive down and right.
    scroll: [2]i32,
    key: KeyPress,
    /// Text typed, or the clipboard's text asked for; copied by the UI.
    text: []const u8,
    paste: []const u8,
    /// The window got or lost the keyboard.
    focus: bool,
};

/// What came since the last frame.
pub const Frame = struct {
    pointer: ?[2]i32 = null,
    down: bool = false,
    /// The button went down, or up, at least once.
    pressed: bool = false,
    released: bool = false,
    /// Where it went down first.
    press_at: ?[2]i32 = null,
    scroll: [2]i32 = .{ 0, 0 },
    keys: std.ArrayList(KeyPress) = .empty,
    text: std.ArrayList(u8) = .empty,
    /// The clipboard's text, when it came.
    paste: std.ArrayList(u8) = .empty,
    pasted: bool = false,
    focused: bool = true,

    pub fn deinit(self: *Frame, gpa: std.mem.Allocator) void {
        self.keys.deinit(gpa);
        self.text.deinit(gpa);
        self.paste.deinit(gpa);
    }

    pub fn add(self: *Frame, gpa: std.mem.Allocator, event: Event) !void {
        switch (event) {
            .pointer => |at| self.pointer = at,
            .leave => self.pointer = null,
            .button => |button| self.click(button.pressed, button.at),
            .scroll => |by| self.scroll = .{ self.scroll[0] +| by[0], self.scroll[1] +| by[1] },
            .key => |press| try self.keys.append(gpa, press),
            .text => |text| try self.text.appendSlice(gpa, text),
            .paste => |text| try self.pastedText(gpa, text),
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
};
