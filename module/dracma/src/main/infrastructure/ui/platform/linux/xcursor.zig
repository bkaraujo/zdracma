//! The cursor themes of the system (the Xcursor files GNOME and KDE draw from too), for a compositor that does not draw
//! the pointer's shapes itself. A theme is a folder of files, one per cursor name, each with images of a few sizes; the
//! folders are looked for where libXcursor looks (`XCURSOR_PATH`, or the icons of the user and of the system), the
//! theme being `XCURSOR_THEME`, the system's `default`, what they inherit, then the usual ones. The files are read by
//! the driver (`Reader`).
//!
//! The interface of `platform/linux/xcursor/`, for the rest of `platform/`.
const types = @import("infrastructure/ui/platform/linux/xcursor/types.zig");
pub const Reader = types.Reader;
pub const Settings = types.Settings;
pub const Themes = types.Themes;
const xcursor = @import("infrastructure/ui/platform/linux/xcursor/xcursor.zig");
pub const names = xcursor.names;
pub const parse = xcursor.parse;
