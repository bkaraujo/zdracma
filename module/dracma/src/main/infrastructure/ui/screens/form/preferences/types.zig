//! The types of `screens/form/preferences`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const i18n = @import("commons/i18n.zig");
const domain = @import("domain/preferences.zig");
const messages = @import("domain/shared.zig").messages;
const preferences = @import("infrastructure/ui/screens/form/preferences/preferences.zig");
const editors = @import("infrastructure/ui/widgets.zig").editor;
const toasts = @import("infrastructure/ui/widgets.zig").toast;

/// Where `settings.txt` is.
pub const Folder = struct { io: Io, dir: Io.Dir };

/// The numbers of the display, each typed in a field.
pub const numbers = [_]struct { domain.Setting, []const u8 }{
    .{ .SCROLL_FACTOR, messages.text("settings.ui.scroll") },
    .{ .FONT_SIDE, messages.text("settings.ui.font.side") },
    .{ .FONT_SCREENS, messages.text("settings.ui.font.screens") },
};

/// What the screen gets on a frame, besides the UI.
pub const Frame = struct { scratch: Allocator, catalog: ?i18n.Catalog, now: i64 };

/// Some of the preferences: settings by their name, and the scheme of colors.
pub const Names = struct { settings: std.EnumSet(domain.Setting) = .empty, scheme: bool = false };

/// The settings in use, the notices that follow them, and what the screen edits until it is saved.
pub const Preferences = struct {
    settings: domain.Settings = .{},
    toasts: toasts.Toasts = .{},
    folder: ?Folder = null,
    /// The tab shown; the screen opens on the first.
    tab: usize = 0,
    /// What the screen edits, until it is saved.
    seconds: editors.Editor,
    place: u8 = 6,
    limit: u8 = 3,
    said: toasts.Note = .{},
    /// The display, as typed, in the order of `numbers`.
    display: [numbers.len]editors.Editor,
    display_said: toasts.Note = .{},
    /// A font changed by the wheel since the last frame, and when it is to be kept.
    resized: bool = false,
    save_at: ?i64 = null,
    /// What the user set in this session: what the account has of it, read meanwhile, comes too late.
    chosen: Names = .{},
    /// What was set and not sent to the account yet.
    unsent: Names = .{},

    pub const init = preferences.init;
    pub const deinit = preferences.deinit;
    pub const load = preferences.load;
    pub const keptTheme = preferences.keptTheme;
    pub const keepTheme = preferences.keepTheme;
    pub const take = preferences.take;
    pub const changes = preferences.changes;
    pub const step = preferences.step;
    pub const settle = preferences.settle;
    pub const build = preferences.build;
};
