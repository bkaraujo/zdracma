// imports: 13
//! Configuração: the notices (toasts) of what was done, where on the window they show, how long each stays and how
//! many show at once. Kept in `settings.txt`, beside the book; saving shows a notice, already as it was set.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const i18n = @import("commons/i18n.zig");
const domain = @import("domain/preferences/settings.zig");
const messages = @import("domain/shared/messages.zig");
const stores = @import("infrastructure/persistence/settings_file.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const Theme = themes.Theme;
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const buttons = @import("infrastructure/ui/widgets/button.zig");
const editors = @import("infrastructure/ui/widgets/editor.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");
const toasts = @import("infrastructure/ui/widgets/toast.zig");

/// Where `settings.txt` is.
pub const Folder = struct { io: Io, dir: Io.Dir };

/// The places, as `Place` numbers them: along the top, then along the bottom.
pub const places = [_][]const u8{
    messages.text("settings.ui.place.1"), messages.text("settings.ui.place.2"), messages.text("settings.ui.place.3"),
    messages.text("settings.ui.place.4"), messages.text("settings.ui.place.5"), messages.text("settings.ui.place.6"),
};

pub const saved = messages.text("settings.ui.saved");

pub const Preferences = struct {
    settings: domain.Settings = .{},
    toasts: toasts.Toasts = .{},
    folder: ?Folder = null,
    /// What the screen edits, until it is saved.
    seconds: editors.Editor,
    place: u8 = 6,
    limit: u8 = 3,
    said: Line = .{},

    pub fn init(gpa: Allocator) Preferences {
        return .{ .seconds = .init(gpa) };
    }

    pub fn deinit(self: *Preferences) void {
        self.seconds.deinit();
    }

    /// The settings of `folder`; without it, or when they can't be read, the defaults. `scratch` is an arena.
    pub fn load(self: *Preferences, folder: ?Folder, scratch: Allocator) !void {
        self.folder = folder;
        if (folder) |found| self.settings = stores.load(found.io, found.dir, scratch) catch .{};
        try self.apply();
    }

    /// The theme kept in the folder, by its name; null without one. `scratch` is an arena.
    pub fn keptTheme(self: *const Preferences, scratch: Allocator) !?[]const u8 {
        const found = self.folder orelse return null;
        return stores.loadTheme(found.io, found.dir, scratch);
    }

    /// Keeps the theme chosen; what can't be written stays only in this window.
    pub fn keepTheme(self: *const Preferences, name: []const u8) void {
        const found = self.folder orelse return;
        stores.saveTheme(found.io, found.dir, name) catch {};
    }

    /// The notices take the settings, and the screen shows them.
    fn apply(self: *Preferences) !void {
        const settings = &self.settings;
        self.toasts.configure(settings.of(.DURATION_TOAST), settings.of(.TOAST_LIMIT), settings.of(.TOAST_POSITION));
        self.place = settings.of(.TOAST_POSITION);
        self.limit = settings.of(.TOAST_LIMIT);
        var buffer: [4]u8 = undefined;
        try self.seconds.set(try std.fmt.bufPrint(&buffer, "{d}", .{settings.of(.DURATION_TOAST)}));
        self.said = .{};
    }

    // parameters: 6
    pub fn build(self: *Preferences, ui: *Ui, theme: *const Theme, scratch: Allocator, catalog: ?i18n.Catalog, now: i64) !void {
        const cards = @import("infrastructure/ui/widgets/card.zig");
        try cards.begin(ui, theme, .{ .name = "notices" }, .{ .width = .{ .grow = 1 } });
        try texts.label(ui, theme, .{ .name = "title" }, messages.text("settings.ui.title"), .{ .kind = .heading });
        try texts.label(ui, theme, .{ .name = "text" }, messages.text("settings.ui.text"), .{ .kind = .muted });
        try caption(ui, theme, "seconds_label", messages.text("settings.ui.seconds"));

        const fields = @import("infrastructure/ui/widgets/field.zig");
        const typed = try fields.field(ui, theme, .{ .name = "seconds" }, &self.seconds, .{ .width = .{ .fixed = ui.px(96) }, .justify = .end });
        try caption(ui, theme, "place_label", messages.text("settings.ui.place"));
        try self.placeGrid(ui, theme);
        try caption(ui, theme, "limit_label", messages.text("settings.ui.limit"));
        try self.limits(ui, theme);

        const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
        try dialogs.said(ui, theme, self.said.text());
        try dialogs.actions(ui, theme);
        const pressed = try buttons.button(ui, theme, .{ .name = "save" }, messages.text("ui.common.save"), .{ .kind = .primary });
        try ui.close();
        try cards.end(ui);
        if (pressed or typed.submitted) try self.save(scratch, catalog, now);
    }

    /// Two rows of three: the top of the window, then its bottom.
    fn placeGrid(self: *Preferences, ui: *Ui, theme: *const Theme) !void {
        _ = try ui.open(.{ .name = "places" }, .{ .gap = ui.px(theme.space.small) });
        for (0..2) |row| {
            _ = try ui.open(.{ .index = row }, .{ .axis = .row, .gap = ui.px(theme.space.small) });
            for (0..3) |column| {
                const number: u8 = @intCast(row * 3 + column + 1);
                const text = places[number - 1];
                const width: uis.Size = .{ .fixed = ui.px(170) };
                if (try choice(ui, theme, number, text, self.place == number, width)) self.place = number;
            }
            try ui.close();
        }
        try ui.close();
    }

    fn limits(self: *Preferences, ui: *Ui, theme: *const Theme) !void {
        _ = try ui.open(.{ .name = "limits" }, .{ .axis = .row, .gap = ui.px(theme.space.small) });
        const range = domain.Setting.TOAST_LIMIT.range();
        for (range[0]..range[1] + 1) |count| {
            const number: u8 = @intCast(count);
            const text = "12345"[number - 1 .. number];
            if (try choice(ui, theme, number, text, self.limit == number, .{ .fixed = ui.px(theme.row + 8) })) self.limit = number;
        }
        try ui.close();
    }

    /// The time is checked by the domain; what can't be saved is said and nothing changes.
    fn save(self: *Preferences, scratch: Allocator, catalog: ?i18n.Catalog, now: i64) !void {
        var next = self.settings;
        switch (domain.set(&next, @tagName(domain.Setting.DURATION_TOAST), self.seconds.slice())) {
            .refused => |refused| return self.said.set(try said(scratch, catalog, refused)),
            .done => {},
        }
        next.values.set(.TOAST_POSITION, self.place);
        next.values.set(.TOAST_LIMIT, self.limit);
        if (self.folder) |found| stores.save(found.io, found.dir, &next) catch return self.said.set(messages.text("settings.ui.save_failed"));
        self.settings = next;
        try self.apply();
        self.toasts.push(saved, now);
    }
};

/// A line kept from one frame to the next.
pub const Line = struct {
    buffer: [200]u8 = undefined,
    len: u8 = 0,

    pub fn set(self: *Line, line: []const u8) void {
        const size = @min(line.len, self.buffer.len);
        @memcpy(self.buffer[0..size], line[0..size]);
        self.len = @intCast(size);
    }

    pub fn text(self: *const Line) []const u8 {
        return self.buffer[0..self.len];
    }
};

fn caption(ui: *Ui, theme: *const Theme, name: []const u8, text: []const u8) !void {
    try texts.label(ui, theme, .{ .name = name }, text, .{ .kind = .tag });
}

/// One of a set of buttons, the chosen one marked; true when pressed.
// parameters: 6
fn choice(ui: *Ui, theme: *const Theme, number: u8, text: []const u8, chosen: bool, width: uis.Size) !bool {
    const kind: buttons.Kind = if (chosen) .primary else .secondary;
    return buttons.button(ui, theme, .{ .index = number }, text, .{ .kind = kind, .width = width });
}

fn said(scratch: Allocator, catalog: ?i18n.Catalog, refused: anytype) ![]const u8 {
    const found = catalog orelse return refused.key;
    var out: std.Io.Writer.Allocating = .init(scratch);
    try refused.render(&out.writer, found, .pt_BR);
    return out.written();
}
