//! The types of `toolkit/input`. The functions are in the other files of the directory; a type names the ones that are
//! its methods.
const std = @import("std");

const Id = @import("infrastructure/ui/toolkit/id.zig").Id;
const batchs = @import("infrastructure/ui/toolkit/input/batch.zig");
const input = @import("infrastructure/ui/toolkit/input/input.zig");
const queue = @import("infrastructure/ui/toolkit/input/queue.zig");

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

    pub const deinit = input.deinit;
    pub const edited = input.edited;
    pub const add = input.add;
    pub const acted = input.acted;
    pub const next = input.next;
    pub const takePaste = input.takePaste;
    pub const take = input.take;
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

    pub const deinit = queue.deinit;
    pub const empty = queue.empty;
    pub const push = queue.push;
    pub const take = queue.take;
};

/// The events of one pass, as they are taken: the moves of the pointer and the wheel, and either what is typed, one key
/// that does something, or a click.
pub const Batch = struct {
    typed: bool = false,
    clicked: bool = false,
    /// Nothing else fits: what comes next is for the screen this pass leaves.
    closed: bool = false,
    /// The last one was the key of the space, which also types it.
    space: bool = false,

    pub const fits = batchs.fits;
};
