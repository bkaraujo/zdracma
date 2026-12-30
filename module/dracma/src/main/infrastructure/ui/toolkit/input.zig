//! What the UI is told of the user, in its own types: the app turns the platform's events into these (the UI does not
//! know the platform). Positions are physical pixels of the window.
const std = @import("std");

const Id = @import("infrastructure/ui/toolkit/id.zig").Id;

/// The keys the UI tells apart; the text typed comes on its own, as `Event.text`.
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
    f5,
    /// One that types `codepoint` (with Control, a shortcut such as Control+C).
    character,
    other,
};

/// The keys held with another; `Frame.take` wants exactly these, no more.
pub const Modifiers = struct { shift: bool = false, control: bool = false, alt: bool = false };

/// A key that went down; `codepoint` is what a `character` types.
pub const KeyPress = struct { key: Key, codepoint: u21 = 0, modifiers: Modifiers = .{} };

/// One thing the user did; `pointer` is where the pointer went.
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
    /// Goes up each time the person changes what a screen holds (typed or picked): a refusal shown before it goes.
    edits: u32 = 0,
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
    /// The part that asked for the clipboard's text: what comes when the keyboard is elsewhere is not for it.
    asker: ?Id = null,
    focused: bool = true,
    /// Tab moved the keyboard at the end of the frame before: what scrolls shows the part it went to.
    tabbed: bool = false,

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
};

/// What came, in order, until a pass of the frame takes it. A frame may bring many events (fast typing, a slow frame),
/// and `Frame` does not say what came first: each pass takes only the ones whose order does not matter among them, so
/// what follows a key that may move the keyboard (Tab, Enter, an arrow) or a click goes to where it left it.
pub const Queue = struct {
    held: std.ArrayList(Held) = .empty,
    /// The bytes of the texts held.
    bytes: std.ArrayList(u8) = .empty,
    /// The next one to take.
    head: usize = 0,

    /// An event; the text of one that has it is in `bytes`, from `start` to `end`.
    const Held = struct { event: Event, start: usize = 0, end: usize = 0 };

    pub fn deinit(self: *Queue, gpa: std.mem.Allocator) void {
        self.held.deinit(gpa);
        self.bytes.deinit(gpa);
    }

    pub fn empty(self: *const Queue) bool {
        return self.head == self.held.items.len;
    }

    /// Keeps `event`, its text copied. A move of the pointer right after another takes its place: only where it stopped
    /// matters, and the moves that ask for no frame would pile up.
    pub fn push(self: *Queue, gpa: std.mem.Allocator, event: Event) std.mem.Allocator.Error!void {
        if (moves(event) and !self.empty()) {
            const last = &self.held.items[self.held.items.len - 1];
            if (moves(last.event)) {
                last.event = event;
                return;
            }
        }
        const text = switch (event) {
            .text, .paste => |found| found,
            else => "",
        };
        const start = self.bytes.items.len;
        try self.bytes.appendSlice(gpa, text);
        try self.held.append(gpa, .{ .event = event, .start = start, .end = self.bytes.items.len });
    }

    /// Hands the events of the next pass to `frame`; none left, it is ready for the next frame.
    pub fn take(self: *Queue, gpa: std.mem.Allocator, frame: *Frame) std.mem.Allocator.Error!void {
        var batch: Batch = .{};
        while (self.head < self.held.items.len) : (self.head += 1) {
            const held = self.held.items[self.head];
            const text = self.bytes.items[held.start..held.end];
            const event: Event = switch (held.event) {
                .text => .{ .text = text },
                .paste => .{ .paste = text },
                else => held.event,
            };
            if (!batch.fits(event)) return;
            try frame.add(gpa, event);
        }
        self.held.clearRetainingCapacity();
        self.bytes.clearRetainingCapacity();
        self.head = 0;
    }
};

/// Whether `event` only says where the pointer is.
fn moves(event: Event) bool {
    return event == .pointer or event == .leave;
}

/// The events of one pass, as they are taken: the moves of the pointer and the wheel, and either what is typed, one key
/// that does something, or a click.
const Batch = struct {
    typed: bool = false,
    clicked: bool = false,
    /// Nothing else fits: what comes next is for the screen this pass leaves.
    closed: bool = false,
    /// The last one was the key of the space, which also types it.
    space: bool = false,

    /// Whether `event` goes in this pass; the first one always does.
    fn fits(self: *Batch, event: Event) bool {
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
            .key => |press| return self.key(press),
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
};
