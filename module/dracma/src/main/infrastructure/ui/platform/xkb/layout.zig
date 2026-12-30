//! The keyboard layout of the system, read in Zig with no library: the `keyboard.Keymap` of the Wayland window (the
//! compositor's text, `text.zig`) and the `Layout` of the X11 one (the server's tables, `core.zig`), with the
//! modifiers the system says and the Compose table of the locale (`compose.zig`). Each keymap read replaces the
//! last; the Compose table is read once, at the start.
const std = @import("std");
const Allocator = std.mem.Allocator;

const events = @import("infrastructure/ui/platform/event.zig");
const keyboard = @import("infrastructure/ui/platform/linux/keyboard.zig");
const xcursor = @import("infrastructure/ui/platform/linux/xcursor.zig");
const x11_input = @import("infrastructure/ui/platform/x11/input.zig");
const compose = @import("infrastructure/ui/platform/xkb/compose.zig");
const core = @import("infrastructure/ui/platform/xkb/core.zig");
const keymaps = @import("infrastructure/ui/platform/xkb/keymap.zig");

/// XKB's key codes: Linux's plus 8.
const evdev_offset = 8;

/// Where the Compose files are, as the environment says: `XCOMPOSEFILE`, `HOME`, `XLOCALEDIR` and the locales to try
/// (`LC_ALL`, `LC_CTYPE`, `LANG`, then Portuguese and English).
pub const Settings = struct {
    file: ?[]const u8 = null,
    home: ?[]const u8 = null,
    locale_dir: ?[]const u8 = null,
    locales: []const []const u8 = &.{},
};

/// The system's directory of the Compose files when `XLOCALEDIR` does not say one.
pub const system_dir = "/usr/share/X11/locale";

/// The keyboard of the window: the keymap in use (null until one is read), the state the system last said and the
/// Compose sequence being typed. The driver keeps it: the session points to it.
pub const Layout = struct {
    gpa: Allocator,
    /// The keymap, made anew in it at each load.
    keymap_arena: std.heap.ArenaAllocator,
    compose_arena: std.heap.ArenaAllocator,
    map: ?keymaps.Keymap = null,
    state: keymaps.State = .{},
    compose: compose.State = .{ .table = .{} },

    pub fn init(gpa: Allocator, reader: xcursor.Reader, settings: Settings) Allocator.Error!Layout {
        var result: Layout = .{ .gpa = gpa, .keymap_arena = .init(gpa), .compose_arena = .init(gpa) };
        errdefer result.compose_arena.deinit();
        result.compose.table = try composeTable(result.compose_arena.allocator(), reader, settings);
        return result;
    }

    pub fn deinit(self: *Layout) void {
        self.keymap_arena.deinit();
        self.compose_arena.deinit();
    }

    /// The `keyboard.Keymap` of this; `self` lives as long as the session.
    pub fn keymap(self: *Layout) keyboard.Keymap {
        return .{ .context = self, .loadFn = loadFd, .modifiersFn = modifiers, .keyFn = key, .composeFn = composeKey };
    }

    /// The layout of the X11 window: `keymap()` made from the server's tables.
    pub fn x11(self: *Layout) x11_input.Layout {
        return .{ .keymap = self.keymap(), .mappingFn = mapping };
    }

    /// The compositor's text becomes the keymap; false (and the last one kept) when it is not XKB's.
    pub fn loadText(self: *Layout, text: []const u8) bool {
        var next: std.heap.ArenaAllocator = .init(self.gpa);
        const text_parser = @import("infrastructure/ui/platform/xkb/text.zig");
        const map = text_parser.parse(next.allocator(), text) catch {
            next.deinit();
            return false;
        };
        self.use(next, map);
        return true;
    }

    /// The server's tables become the keymap; false (and the last one kept) when there is no memory for it.
    pub fn loadMapping(self: *Layout, tables: core.Mapping) bool {
        var next: std.heap.ArenaAllocator = .init(self.gpa);
        const map = core.keymap(next.allocator(), tables) catch {
            next.deinit();
            return false;
        };
        self.use(next, map);
        return true;
    }

    fn use(self: *Layout, arena: std.heap.ArenaAllocator, map: keymaps.Keymap) void {
        self.keymap_arena.deinit();
        self.keymap_arena = arena;
        self.map = map;
    }
};

/// The Compose table of `settings`: the user's file (`XCOMPOSEFILE` or `~/.XCompose`) when it has sequences, else the
/// locale's, the first of `locales` that `compose.dir` lists; empty when there is none.
pub fn composeTable(arena: Allocator, reader: xcursor.Reader, settings: Settings) Allocator.Error!compose.Table {
    const system = settings.locale_dir orelse system_dir;
    const dir = reader.readFn(reader.context, arena, try std.fmt.allocPrint(arena, "{s}/compose.dir", .{system})) orelse "";
    var places: compose.Places = .{ .system = system, .home = settings.home };
    for (settings.locales) |locale| {
        places.locale = compose.localeFile(dir, locale);
        if (places.locale != null) break;
    }
    const user = settings.file orelse if (settings.home) |home| try std.fmt.allocPrint(arena, "{s}/.XCompose", .{home}) else null;
    if (user) |path| {
        const table = try compose.Table.load(arena, reader, places, path);
        if (table.sequences.len > 0) return table;
    }
    const file = places.locale orelse return .{};
    return compose.Table.load(arena, reader, places, try std.fmt.allocPrint(arena, "{s}/{s}", .{ system, file }));
}

/// The compositor's keymap, `size` bytes of `fd` (the last one a NUL), read in place.
// coverage: off
fn loadFd(context: *anyopaque, fd: i32, size: u32) bool {
    const linux = std.os.linux;
    const self: *Layout = @ptrCast(@alignCast(context));
    defer _ = linux.close(fd);
    if (size == 0) return false;
    const address = linux.mmap(null, size, .{ .READ = true }, .{ .TYPE = .PRIVATE }, fd, 0);
    if (linux.errno(address) != .SUCCESS) return false;
    defer _ = linux.munmap(@ptrFromInt(address), size);
    const text: [*]const u8 = @ptrFromInt(address);
    return self.loadText(std.mem.sliceTo(text[0..size], 0));
}

fn mapping(context: *anyopaque, tables: core.Mapping) bool {
    const self: *Layout = @ptrCast(@alignCast(context));
    return self.loadMapping(tables);
}

/// `wl_keyboard.modifiers` (pressed, latched, locked, group), or the `state` of an X event put the same way.
fn modifiers(context: *anyopaque, mask: [4]u32) events.Modifiers {
    const self: *Layout = @ptrCast(@alignCast(context));
    const map = self.map orelse return .{};
    self.state = .{ .mods = mask[0] | mask[1] | mask[2], .group = mask[3] };
    return map.modifiers(self.state.mods);
}

fn key(context: *anyopaque, code: u32) keyboard.Translated {
    const self: *Layout = @ptrCast(@alignCast(context));
    const map = self.map orelse return .{};
    const translated = map.translate(code +| evdev_offset, self.state);
    return .{ .sym = translated.sym, .text = translated.text, .repeats = map.repeats(code +| evdev_offset) };
}

/// A key pressed, through the Compose table: a dead key or part of a sequence types nothing yet, the end of one
/// types its text (nothing when it does not fit in a key's text); any other key is as it was.
fn composeKey(context: *anyopaque, translated: keyboard.Translated) keyboard.Translated {
    const self: *Layout = @ptrCast(@alignCast(context));
    var result = translated;
    switch (self.compose.feed(translated.sym)) {
        .nothing, .cancelled => {},
        .composing => result.text.len = 0,
        .composed => |text| {
            result.text.len = if (text.len <= result.text.bytes.len) @intCast(text.len) else 0;
            @memcpy(result.text.bytes[0..result.text.len], text[0..result.text.len]);
        },
    }
    return result;
}

/// The locales tried, after the environment's: the ones of the layouts the app is made for.
const usual_locales = [_][]const u8{ "pt_BR.UTF-8", "en_US.UTF-8" };

/// The `Settings` of the environment; `locales` holds the names tried, as long as the settings are used.
// coverage: off
pub fn environmentSettings(environment: *const std.process.Environ.Map, locales: *[5][]const u8) Settings {
    var count: usize = 0;
    for ([_][]const u8{ "LC_ALL", "LC_CTYPE", "LANG" }) |name| {
        const value = environment.get(name) orelse continue;
        if (value.len == 0) continue;
        locales[count] = value;
        count += 1;
    }
    for (usual_locales) |locale| {
        locales[count] = locale;
        count += 1;
    }
    return .{
        .file = environment.get("XCOMPOSEFILE"),
        .home = environment.get("HOME"),
        .locale_dir = environment.get("XLOCALEDIR"),
        .locales = locales[0..count],
    };
}
