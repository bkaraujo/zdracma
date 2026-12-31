//! The types of `preferences`. The functions are in `settings.zig`; a type names the ones that are its methods.
const std = @import("std");

const settings = @import("domain/preferences/settings.zig");

/// The colors of the interface: light, dark, or as the system is.
pub const Scheme = enum { light, dark, system };
/// How the account names the scheme, beside the names of `Setting`.
pub const scheme_name = "THEME";
/// A preference as the account keeps it: one of `Setting` or `scheme_name`, and its value as text.
pub const Named = struct { name: []const u8, value: []const u8 };

/// The durations are seconds, from 1 to 60, and their names are those of the Java. The notices (toasts) also have
/// their place on the window (1 to 3 along the top, left to right; 4 to 6 along the bottom) and how many show at once.
/// `SCROLL_FACTOR` multiplies what the wheel moves; the fonts, of the side bar and of the screens, are the logical
/// pixels of the body text, and the rest of each part follows it.
pub const Setting = enum {
    DURATION_TOAST,
    DURATION_HIGHLIGHT,
    TOAST_POSITION,
    TOAST_LIMIT,
    SCROLL_FACTOR,
    FONT_SIDE,
    FONT_SCREENS,

    pub const default = settings.default;
    pub const range = settings.range;
};

/// The preferences the user set; `of` gives the default of the others.
pub const Settings = struct {
    /// Null when never set, or set to what is not a value.
    values: std.enums.EnumArray(Setting, ?u8) = .initFill(null),

    pub const load = settings.load;
    pub const of = settings.of;
    pub const stepped = settings.stepped;
};
