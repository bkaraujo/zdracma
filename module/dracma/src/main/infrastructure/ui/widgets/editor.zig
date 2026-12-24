//! The text of a field and where the caret is, edited without a window: moves by character (UTF-8 aware), selection
//! between `anchor` and `cursor`, insert, delete. The field widget feeds it the keys; tests drive it directly.
const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Editor = struct {
    gpa: Allocator,
    text: std.ArrayList(u8) = .empty,
    /// Byte offsets, always at the start of a character; the selection is between them.
    cursor: usize = 0,
    anchor: usize = 0,
    /// Bytes at most (0: no limit). By default more than any field takes: a long text pasted by mistake is cut.
    limit: usize = 4096,
    /// Pixels scrolled left so the caret shows (kept by the field).
    offset: i32 = 0,

    pub fn init(gpa: Allocator) Editor {
        return .{ .gpa = gpa };
    }

    pub fn deinit(self: *Editor) void {
        self.text.deinit(self.gpa);
    }

    pub fn slice(self: *const Editor) []const u8 {
        return self.text.items;
    }

    /// No text, the caret at the start, keeping the memory.
    pub fn clear(self: *Editor) void {
        self.text.clearRetainingCapacity();
        self.cursor = 0;
        self.anchor = 0;
        self.offset = 0;
    }

    /// Replaces the text; the caret goes to its end.
    pub fn set(self: *Editor, text: []const u8) Allocator.Error!void {
        self.text.clearRetainingCapacity();
        try self.text.appendSlice(self.gpa, text);
        self.cursor = text.len;
        self.anchor = text.len;
    }

    /// Start and end of the selection.
    pub fn selection(self: *const Editor) [2]usize {
        return .{ @min(self.cursor, self.anchor), @max(self.cursor, self.anchor) };
    }

    pub fn selected(self: *const Editor) []const u8 {
        const range = self.selection();
        return self.text.items[range[0]..range[1]];
    }

    /// Puts the caret at `at`; with `extend` the selection grows to it.
    pub fn moveTo(self: *Editor, at: usize, extend: bool) void {
        self.cursor = @min(at, self.text.items.len);
        if (!extend) self.anchor = self.cursor;
    }

    pub fn left(self: *Editor, extend: bool) void {
        const range = self.selection();
        if (!extend and range[0] != range[1]) return self.moveTo(range[0], false);
        self.moveTo(previous(self.text.items, self.cursor), extend);
    }

    pub fn right(self: *Editor, extend: bool) void {
        const range = self.selection();
        if (!extend and range[0] != range[1]) return self.moveTo(range[1], false);
        self.moveTo(following(self.text.items, self.cursor), extend);
    }

    pub fn selectAll(self: *Editor) void {
        self.anchor = 0;
        self.cursor = self.text.items.len;
    }

    /// Types `bytes` over the selection; what passes the limit is left out (whole characters). True when it changed.
    pub fn insert(self: *Editor, bytes: []const u8) Allocator.Error!bool {
        const removed = self.removeSelection();
        const room = if (self.limit == 0) bytes.len else self.limit -| self.text.items.len;
        const kept = bytes[0..boundaryBefore(bytes, @min(room, bytes.len))];
        try self.text.insertSlice(self.gpa, self.cursor, kept);
        self.moveTo(self.cursor + kept.len, false);
        return removed or kept.len > 0;
    }

    /// Backspace: the selection, or the character before the caret.
    pub fn backspace(self: *Editor) bool {
        if (self.removeSelection()) return true;
        if (self.cursor == 0) return false;
        self.anchor = previous(self.text.items, self.cursor);
        return self.removeSelection();
    }

    /// Delete: the selection, or the character after the caret.
    pub fn delete(self: *Editor) bool {
        if (self.removeSelection()) return true;
        if (self.cursor == self.text.items.len) return false;
        self.anchor = following(self.text.items, self.cursor);
        return self.removeSelection();
    }

    fn removeSelection(self: *Editor) bool {
        const range = self.selection();
        if (range[0] == range[1]) return false;
        self.text.replaceRangeAssumeCapacity(range[0], range[1] - range[0], &.{});
        self.moveTo(range[0], false);
        return true;
    }
};

fn isContinuation(byte: u8) bool {
    return byte & 0xC0 == 0x80;
}

/// The start of the character before `at`.
pub fn previous(text: []const u8, at: usize) usize {
    var index = at -| 1;
    while (index > 0 and isContinuation(text[index])) index -= 1;
    return index;
}

/// The start of the character after `at`.
pub fn following(text: []const u8, at: usize) usize {
    var index = @min(at + 1, text.len);
    while (index < text.len and isContinuation(text[index])) index += 1;
    return index;
}

/// The biggest character boundary of `text` at or before `at`.
fn boundaryBefore(text: []const u8, at: usize) usize {
    var index = at;
    while (index > 0 and index < text.len and isContinuation(text[index])) index -= 1;
    return index;
}
