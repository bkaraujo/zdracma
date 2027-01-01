//! The types of `widgets/toast`. The functions are in the other files of the directory; a type names the ones that are
//! its methods.
const note = @import("infrastructure/ui/widgets/toast/note.zig");
const notices = @import("infrastructure/ui/widgets/toast/notice.zig");
const toast = @import("infrastructure/ui/widgets/toast/toast.zig");

/// The most that can show at once, whatever the setting.
pub const max = 5;
/// The bytes kept of a notice's text.
pub const capacity = 120;

/// Where on the window: 1 to 3 along the top, left to right; 4 to 6 along the bottom.
pub const Place = enum(u8) { top_left = 1, top, top_right, bottom_left, bottom, bottom_right };

/// One notice: a copy of its text, and when it showed and goes (milliseconds, the time of the frames).
pub const Notice = struct {
    text: [capacity]u8 = undefined,
    len: u8 = 0,
    since: i64 = 0,
    until: i64 = 0,

    pub const left = notices.left;
};

/// The notices showing, the oldest first, and the settings they follow. It allocates nothing.
pub const Toasts = struct {
    list: [max]Notice = @splat(.{}),
    count: u8 = 0,
    /// How long each one shows (milliseconds), how many at once and where.
    duration: i64 = 3000,
    limit: u8 = 3,
    place: Place = .bottom_right,

    pub const configure = toast.configure;
    pub const push = toast.push;
    pub const expire = toast.expire;
    pub const due = toast.due;
    pub const wake = toast.wake;
    pub const text = toast.text;
    pub const describe = toast.describe;
};

/// A line kept from one frame to the next (what a refusal said): the scratch is gone by the next frame.
pub const Note = struct {
    buffer: [240]u8 = undefined,
    len: u8 = 0,
    /// `Ui.edits` when it was first shown; null until then.
    seen: ?u32 = null,

    pub const shown = note.shown;
    pub const set = note.set;
    pub const text = note.text;
};
