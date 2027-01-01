//! The types of `widgets/editor`. The functions are in `editor.zig`; a type names the ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const editor = @import("infrastructure/ui/widgets/editor/editor.zig");

/// A text being edited, which it owns, with its caret and selection; the app keeps it between frames.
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

    pub const init = editor.init;
    pub const deinit = editor.deinit;
    pub const slice = editor.slice;
    pub const clear = editor.clear;
    pub const set = editor.set;
    pub const selection = editor.selection;
    pub const selected = editor.selected;
    pub const moveTo = editor.moveTo;
    pub const left = editor.left;
    pub const right = editor.right;
    pub const selectAll = editor.selectAll;
    pub const insert = editor.insert;
    pub const backspace = editor.backspace;
    pub const delete = editor.delete;
    pub const deleteTo = editor.deleteTo;
};
