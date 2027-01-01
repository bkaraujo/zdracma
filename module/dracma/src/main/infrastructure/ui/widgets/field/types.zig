//! The types of `widgets/field`.
const uis = @import("infrastructure/ui/toolkit.zig").ui;

/// How a field looks; the `placeholder` shows, muted, while there is no text.
pub const Options = struct {
    placeholder: []const u8 = "",
    width: uis.Size = .{ .grow = 1 },
    /// `.end` keeps the text right (amounts).
    justify: uis.Justify = .start,
    /// Stars in place of the text, which never goes to the clipboard (a password).
    secret: bool = false,
};

/// What happened to the field on this frame: its text changed, Enter was pressed, and whether it has the keyboard.
pub const Result = struct { changed: bool = false, submitted: bool = false, focused: bool = false };

/// The text, its selection and its caret (or the placeholder).
pub const How = struct { focused: bool, options: Options };

/// Where a key's effect goes, and whether the text is a secret.
pub const Keyed = struct { result: *Result, secret: bool };

/// How the text is drawn: its style, and stars for a secret.
pub const Look = struct { style: uis.Style, secret: bool };
