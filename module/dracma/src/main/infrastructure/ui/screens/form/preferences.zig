//! Configuração, in two tabs: Geral and Sobre (`about.zig`). Geral has the notices (toasts) of what was done, where on
//! the window they show, how long each stays and how many show at once; and the display: how fast the wheel scrolls
//! and the fonts of the side bar and of the screens, which Control and the wheel also change, at once (`step`). Kept in
//! `settings.txt`, beside the book, and, with a session, with the account of the user (`shell/account.zig`); saving shows
//! a notice, already as it was set.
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

/// The notice shown when either card, of the notices or of the display, is saved.
pub const saved = messages.text("settings.ui.saved");

/// How long the fonts rest, after Control and the wheel, before they are kept: a turn of the wheel writes once.
const rest_ms = 500;

/// The numbers of the display, each typed in a field.
const numbers = [_]struct { domain.Setting, []const u8 }{
    .{ .SCROLL_FACTOR, messages.text("settings.ui.scroll") },
    .{ .FONT_SIDE, messages.text("settings.ui.font.side") },
    .{ .FONT_SCREENS, messages.text("settings.ui.font.screens") },
};

/// The tabs of the screen, as `Preferences.tab` numbers them.
pub const tabs = [_][]const u8{ messages.text("settings.ui.tab.general"), messages.text("settings.ui.tab.about") };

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

    pub fn init(gpa: Allocator) Preferences {
        return .{ .seconds = .init(gpa), .display = @splat(.init(gpa)) };
    }

    /// A font still resting is kept first.
    pub fn deinit(self: *Preferences) void {
        if (self.resized or self.save_at != null) self.store() catch {};
        self.seconds.deinit();
        for (&self.display) |*editor| editor.deinit();
    }

    /// The settings of `folder`; without it, or when they can't be read, the defaults. `scratch` is an arena.
    pub fn load(self: *Preferences, folder: ?Folder, scratch: Allocator) !void {
        self.folder = folder;
        if (folder) |found| self.settings = stores.load(found.io, found.dir, scratch) catch .{};
        try self.applyNotices();
        try self.applyDisplay();
    }

    /// The theme kept in the folder, by its name; null without one. `scratch` is an arena.
    pub fn keptTheme(self: *const Preferences, scratch: Allocator) !?[]const u8 {
        const found = self.folder orelse return null;
        return stores.loadTheme(found.io, found.dir, scratch);
    }

    /// Keeps the theme chosen and says it; what can't be written stays only in this window, and that is said instead.
    pub fn keepTheme(self: *Preferences, name: []const u8, now: i64) void {
        self.chosen.scheme = true;
        self.unsent.scheme = true;
        if (self.folder) |found| stores.saveTheme(found.io, found.dir, name) catch {
            return self.toasts.push(messages.text("settings.ui.save_failed"), now);
        };
        self.toasts.push(messages.text("shell.scheme.changed"), now);
    }

    /// The preferences the account has come into use, but what the user set meanwhile, and the device keeps them; what
    /// the account has not stays as it is here. The scheme of the account, when it is to be used, is given back.
    pub fn take(self: *Preferences, found: []const domain.Named) !?domain.Scheme {
        if (found.len == 0) return null;
        var scheme: ?domain.Scheme = null;
        for (found) |one| {
            if (std.mem.eql(u8, one.name, domain.scheme_name)) {
                if (!self.chosen.scheme) scheme = std.meta.stringToEnum(domain.Scheme, one.value);
                continue;
            }
            const setting = std.meta.stringToEnum(domain.Setting, one.name) orelse continue;
            if (!self.chosen.settings.contains(setting)) self.settings.load(setting, one.value);
        }
        try self.applyNotices();
        try self.applyDisplay();
        const folder = self.folder orelse return scheme;
        // Only a copy: they are read from the account again on the next sign in.
        stores.save(folder.io, folder.dir, &self.settings) catch {};
        if (scheme) |kept| stores.saveTheme(folder.io, folder.dir, @tagName(kept)) catch {};
        return scheme;
    }

    /// What was set and not sent to the account yet, as it is now, with the scheme in use: from here on it counts as
    /// sent. `scratch` is an arena.
    pub fn changes(self: *Preferences, scratch: Allocator, scheme: domain.Scheme) ![]const domain.Named {
        var found: std.ArrayList(domain.Named) = .empty;
        var settings = self.unsent.settings.iterator();
        while (settings.next()) |setting| {
            const value = try std.fmt.allocPrint(scratch, "{d}", .{self.settings.of(setting)});
            try found.append(scratch, .{ .name = @tagName(setting), .value = value });
        }
        if (self.unsent.scheme) try found.append(scratch, .{ .name = domain.scheme_name, .value = @tagName(scheme) });
        self.unsent = .{};
        return found.items;
    }

    /// The user set `settings`, to be sent to the account.
    fn change(self: *Preferences, settings: []const domain.Setting) void {
        const some: std.EnumSet(domain.Setting) = .initMany(settings);
        self.chosen.settings.setUnion(some);
        self.unsent.settings.setUnion(some);
    }

    /// The notices take the settings, and the screen shows them.
    fn applyNotices(self: *Preferences) !void {
        const settings = &self.settings;
        self.toasts.configure(settings.of(.DURATION_TOAST), settings.of(.TOAST_LIMIT), settings.of(.TOAST_POSITION));
        self.place = settings.of(.TOAST_POSITION);
        self.limit = settings.of(.TOAST_LIMIT);
        var buffer: [4]u8 = undefined;
        try self.seconds.set(try std.fmt.bufPrint(&buffer, "{d}", .{settings.of(.DURATION_TOAST)}));
        self.said = .{};
    }

    /// The screen shows the display in use.
    fn applyDisplay(self: *Preferences) !void {
        for (0..numbers.len) |index| try self.show(index);
        self.display_said = .{};
    }

    fn show(self: *Preferences, index: usize) !void {
        var buffer: [4]u8 = undefined;
        try self.display[index].set(try std.fmt.bufPrint(&buffer, "{d}", .{self.settings.of(numbers[index][0])}));
    }

    /// `font` grows `by` pixels, up to the end of its range. True when it changed: the next frame has it, and it is
    /// kept once it rests (`settle`).
    pub fn step(self: *Preferences, font: domain.Setting, by: i32) !bool {
        const size = self.settings.stepped(font, by);
        if (size == self.settings.of(font)) return false;
        self.settings.values.set(font, size);
        self.resized = true;
        // Sent once it rests, as it is written (`store`).
        self.chosen.settings.insert(font);
        // Only its own field: the others may have something typed and not saved.
        for (numbers, 0..) |number, index| {
            if (number[0] == font) try self.show(index);
        }
        return true;
    }

    /// Once a frame: keeps the fonts that rested. True when one changed since the frame before.
    pub fn settle(self: *Preferences, now: i64) bool {
        if (self.resized) {
            self.resized = false;
            self.save_at = now + rest_ms;
            return true;
        }
        const at = self.save_at orelse return false;
        if (now >= at) self.store() catch self.toasts.push(messages.text("settings.ui.save_failed"), now);
        return false;
    }

    /// Writes the settings in use, where there is a folder.
    fn store(self: *Preferences) !void {
        // The fonts of the wheel, rested.
        if (self.save_at != null) self.unsent.settings.setUnion(self.chosen.settings.intersectWith(.initMany(&.{ .FONT_SIDE, .FONT_SCREENS })));
        self.save_at = null;
        const found = self.folder orelse return;
        try stores.save(found.io, found.dir, &self.settings);
    }

    pub fn build(self: *Preferences, ui: *Ui, theme: *const Theme, frame: Frame) !void {
        const scrollers = @import("infrastructure/ui/widgets/scroller.zig");
        const tab_bars = @import("infrastructure/ui/widgets/tabs.zig");
        _ = try tab_bars.tabs(ui, theme, .{ .name = "tabs" }, &tabs, &self.tab);
        // In a low window, or with a large font, the cards scroll under the tabs.
        try scrollers.shrinking(ui, ui.px(theme.space.large), .fit);
        if (self.tab == 0) {
            try self.noticesCard(ui, theme, frame);
            try self.displayCard(ui, theme, frame);
        } else {
            const abouts = @import("infrastructure/ui/screens/form/about.zig");
            try abouts.build(ui, theme);
        }
        try scrollers.endShrinking(ui);
    }

    fn noticesCard(self: *Preferences, ui: *Ui, theme: *const Theme, frame: Frame) !void {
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
        try dialogs.said(ui, theme, self.said.shown(ui.input.edits));
        try dialogs.actions(ui, theme);
        const pressed = try buttons.button(ui, theme, .{ .name = "save" }, messages.text("ui.common.save"), .{ .kind = .primary });
        try ui.close();
        try cards.end(ui);
        if (pressed or typed.submitted) try self.saveNotices(frame);
    }

    fn displayCard(self: *Preferences, ui: *Ui, theme: *const Theme, frame: Frame) !void {
        const cards = @import("infrastructure/ui/widgets/card.zig");
        try cards.begin(ui, theme, .{ .name = "display" }, .{ .width = .{ .grow = 1 } });
        try texts.label(ui, theme, .{ .name = "title" }, messages.text("settings.ui.display.title"), .{ .kind = .heading });
        try texts.label(ui, theme, .{ .name = "text" }, messages.text("settings.ui.display.text"), .{ .kind = .muted });
        _ = try ui.open(.{ .name = "numbers" }, .{ .axis = .row, .gap = ui.px(theme.space.huge) });

        const fields = @import("infrastructure/ui/widgets/field.zig");
        var submitted = false;
        for (numbers, &self.display, 0..) |number, *editor, index| {
            _ = try ui.open(.{ .index = index }, .{ .gap = ui.px(theme.space.medium) });
            try caption(ui, theme, "label", number[1]);
            const typed = try fields.field(ui, theme, .{ .name = "value" }, editor, .{ .width = .{ .fixed = ui.px(96) }, .justify = .end });
            submitted = submitted or typed.submitted;
            try ui.close();
        }
        try ui.close();

        const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
        try dialogs.said(ui, theme, self.display_said.shown(ui.input.edits));
        try dialogs.actions(ui, theme);
        const pressed = try buttons.button(ui, theme, .{ .name = "save" }, messages.text("ui.common.save"), .{ .kind = .primary });
        try ui.close();
        try cards.end(ui);
        if (pressed or submitted) try self.saveDisplay(frame);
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
    fn saveNotices(self: *Preferences, frame: Frame) !void {
        var next = self.settings;
        switch (domain.set(&next, @tagName(domain.Setting.DURATION_TOAST), self.seconds.slice())) {
            .refused => |refused| return self.said.set(try said(frame, refused)),
            .done => {},
        }
        next.values.set(.TOAST_POSITION, self.place);
        next.values.set(.TOAST_LIMIT, self.limit);
        if (!self.keep(next)) return self.said.set(messages.text("settings.ui.save_failed"));
        self.change(&.{ .DURATION_TOAST, .TOAST_POSITION, .TOAST_LIMIT });
        try self.applyNotices();
        self.toasts.push(saved, frame.now);
    }

    /// As `saveNotices`: all the numbers, or none.
    fn saveDisplay(self: *Preferences, frame: Frame) !void {
        var next = self.settings;
        for (numbers, &self.display) |number, *editor| {
            switch (domain.set(&next, @tagName(number[0]), editor.slice())) {
                .refused => |refused| return self.display_said.set(try said(frame, refused)),
                .done => {},
            }
        }
        if (!self.keep(next)) return self.display_said.set(messages.text("settings.ui.save_failed"));
        self.change(&.{ .SCROLL_FACTOR, .FONT_SIDE, .FONT_SCREENS });
        try self.applyDisplay();
        self.toasts.push(saved, frame.now);
    }

    /// `next` written and in use; false, and nothing changes, when it can't be written.
    fn keep(self: *Preferences, next: domain.Settings) bool {
        const before = self.settings;
        self.settings = next;
        self.store() catch {
            self.settings = before;
            return false;
        };
        return true;
    }
};

fn caption(ui: *Ui, theme: *const Theme, name: []const u8, text: []const u8) !void {
    try texts.label(ui, theme, .{ .name = name }, text, .{ .kind = .tag });
}

/// One of a set of buttons, the chosen one marked; true when pressed.
// parameters: 6
fn choice(ui: *Ui, theme: *const Theme, number: u8, text: []const u8, chosen: bool, width: uis.Size) !bool {
    const kind: buttons.Kind = if (chosen) .primary else .secondary;
    const pressed = try buttons.button(ui, theme, .{ .index = number }, text, .{ .kind = kind, .width = width });
    if (pressed) ui.input.edited();
    return pressed;
}

fn said(frame: Frame, refused: anytype) ![]const u8 {
    const found = frame.catalog orelse return refused.key;
    var out: std.Io.Writer.Allocating = .init(frame.scratch);
    try refused.render(&out.writer, found, .pt_BR);
    return out.written();
}
