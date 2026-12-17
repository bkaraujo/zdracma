//! The keyboard layout of the system, from libxkbcommon loaded at run time (`std.DynLib`, no link to it): the
//! `keyboard.Keymap` of the program. With no such library the window still opens, without keys.
// coverage: off
const std = @import("std");
const linux = std.os.linux;

const events = @import("infrastructure/ui/platform/event.zig");
const keyboard = @import("infrastructure/ui/platform/linux/keyboard.zig");
const x11_input = @import("infrastructure/ui/platform/x11/input.zig");
const x11_properties = @import("infrastructure/ui/platform/x11/properties.zig");

const Context = opaque {};
const Map = opaque {};
const State = opaque {};
const ComposeTable = opaque {};
const ComposeState = opaque {};
/// `struct xkb_rule_names`: rules, model, layout, variant and options; an empty one is the default.
const RuleNames = extern struct { names: [5][*:0]const u8 };

/// `XKB_KEYMAP_FORMAT_TEXT_V1`, `XKB_STATE_MODS_EFFECTIVE`, and xkb's key codes: Linux's plus 8.
const format_text_v1 = 1;
const mods_effective = 1 << 3;
const evdev_offset = 8;
/// `XKB_COMPOSE_COMPOSING`, `_COMPOSED` and `_CANCELLED`.
const composing = 1;
const composed = 2;
const cancelled = 3;

/// The functions used, each `xkb_<name>` in the library.
const Api = struct {
    context_new: *const fn (flags: c_int) callconv(.c) ?*Context,
    context_unref: *const fn (context: ?*Context) callconv(.c) void,
    keymap_new_from_string: *const fn (context: *Context, text: [*:0]const u8, format: c_int, flags: c_int) callconv(.c) ?*Map,
    keymap_new_from_names: *const fn (context: *Context, names: *const RuleNames, flags: c_int) callconv(.c) ?*Map,
    keymap_unref: *const fn (map: ?*Map) callconv(.c) void,
    keymap_key_repeats: *const fn (map: *Map, key: u32) callconv(.c) c_int,
    state_new: *const fn (map: *Map) callconv(.c) ?*State,
    state_unref: *const fn (state: ?*State) callconv(.c) void,
    state_update_mask: *const fn (state: *State, u32, u32, u32, u32, u32, u32) callconv(.c) c_int,
    state_key_get_one_sym: *const fn (state: *State, key: u32) callconv(.c) u32,
    state_key_get_utf8: *const fn (state: *State, key: u32, buffer: [*]u8, size: usize) callconv(.c) c_int,
    state_mod_name_is_active: *const fn (state: *State, name: [*:0]const u8, kind: c_int) callconv(.c) c_int,
    compose_table_new_from_locale: *const fn (context: *Context, locale: [*:0]const u8, flags: c_int) callconv(.c) ?*ComposeTable,
    compose_table_unref: *const fn (table: ?*ComposeTable) callconv(.c) void,
    compose_state_new: *const fn (table: *ComposeTable, flags: c_int) callconv(.c) ?*ComposeState,
    compose_state_unref: *const fn (state: ?*ComposeState) callconv(.c) void,
    compose_state_feed: *const fn (state: *ComposeState, sym: u32) callconv(.c) c_int,
    compose_state_get_status: *const fn (state: *ComposeState) callconv(.c) c_int,
    compose_state_get_utf8: *const fn (state: *ComposeState, buffer: [*]u8, size: usize) callconv(.c) c_int,
};

pub const Xkb = struct {
    library: std.DynLib,
    api: Api,
    context: *Context,
    map: ?*Map = null,
    state: ?*State = null,
    /// The dead keys and the Compose key (`~` then `a` types `ã`); without a table, a dead key types nothing.
    compose_table: ?*ComposeTable = null,
    compose: ?*ComposeState = null,

    /// Null when the system has no libxkbcommon, or one without the functions used.
    pub fn open() ?Xkb {
        var library = std.DynLib.open("libxkbcommon.so.0") catch return null;
        var api: Api = undefined;
        inline for (@typeInfo(Api).@"struct".field_names, @typeInfo(Api).@"struct".field_types) |name, kind| {
            @field(api, name) = library.lookup(kind, "xkb_" ++ name) orelse {
                library.close();
                return null;
            };
        }
        const context = api.context_new(0) orelse {
            library.close();
            return null;
        };
        var result: Xkb = .{ .library = library, .api = api, .context = context };
        result.openCompose();
        return result;
    }

    fn openCompose(self: *Xkb) void {
        const locales = [_][*:0]const u8{ "pt_BR.UTF-8", "en_US.UTF-8" };
        for (locales) |locale| {
            const table = self.api.compose_table_new_from_locale(self.context, locale, 0) orelse continue;
            self.compose = self.api.compose_state_new(table, 0) orelse {
                self.api.compose_table_unref(table);
                continue;
            };
            self.compose_table = table;
            return;
        }
    }

    pub fn close(self: *Xkb) void {
        self.api.compose_state_unref(self.compose);
        self.api.compose_table_unref(self.compose_table);
        self.api.state_unref(self.state);
        self.api.keymap_unref(self.map);
        self.api.context_unref(self.context);
        self.library.close();
    }

    /// The `keyboard.Keymap` of this; `self` lives as long as the session.
    pub fn keymap(self: *Xkb) keyboard.Keymap {
        return .{ .context = self, .loadFn = load, .modifiersFn = modifiers, .keyFn = key, .composeFn = composeKey };
    }

    fn load(context: *anyopaque, fd: i32, size: u32) bool {
        const self: *Xkb = @ptrCast(@alignCast(context));
        defer _ = linux.close(fd);
        if (size == 0) return false;
        const address = linux.mmap(null, size, .{ .READ = true }, .{ .TYPE = .PRIVATE }, fd, 0);
        if (linux.errno(address) != .SUCCESS) return false;
        defer _ = linux.munmap(@ptrFromInt(address), size);
        const text: [*]const u8 = @ptrFromInt(address);
        if (text[size - 1] != 0) return false;
        const map = self.api.keymap_new_from_string(self.context, @ptrCast(text), format_text_v1, 0) orelse return false;
        return self.use(map);
    }

    /// The layout of the X11 window: `keymap()` with the keymap made from the names the X server publishes.
    pub fn layout(self: *Xkb) x11_input.Layout {
        return .{ .keymap = self.keymap(), .namesFn = names };
    }

    fn names(context: *anyopaque, given: x11_properties.Names) bool {
        const self: *Xkb = @ptrCast(@alignCast(context));
        var storage: [5][256:0]u8 = undefined;
        var rules: RuleNames = undefined;
        for (given, &storage, &rules.names) |name, *into, *pointer| {
            const length = @min(name.len, into.len);
            @memcpy(into[0..length], name[0..length]);
            into[length] = 0;
            pointer.* = into[0..length :0];
        }
        const map = self.api.keymap_new_from_names(self.context, &rules, 0) orelse return false;
        return self.use(map);
    }

    /// `map` becomes the keymap, with a state of its own; false (and `map` released) when no state can be made.
    fn use(self: *Xkb, map: *Map) bool {
        const state = self.api.state_new(map) orelse {
            self.api.keymap_unref(map);
            return false;
        };
        self.api.state_unref(self.state);
        self.api.keymap_unref(self.map);
        self.map = map;
        self.state = state;
        return true;
    }

    fn modifiers(context: *anyopaque, mask: [4]u32) events.Modifiers {
        const self: *Xkb = @ptrCast(@alignCast(context));
        const state = self.state orelse return .{};
        _ = self.api.state_update_mask(state, mask[0], mask[1], mask[2], 0, 0, mask[3]);
        return .{
            .shift = self.active(state, "Shift"),
            .control = self.active(state, "Control"),
            .alt = self.active(state, "Mod1"),
            .super = self.active(state, "Mod4"),
            .caps_lock = self.active(state, "Lock"),
        };
    }

    fn active(self: *Xkb, state: *State, name: [*:0]const u8) bool {
        return self.api.state_mod_name_is_active(state, name, mods_effective) == 1;
    }

    fn key(context: *anyopaque, code: u32) keyboard.Translated {
        const self: *Xkb = @ptrCast(@alignCast(context));
        const state = self.state orelse return .{};
        const map = self.map orelse return .{};
        const xkb_code = code + evdev_offset;
        var result: keyboard.Translated = .{
            .sym = self.api.state_key_get_one_sym(state, xkb_code),
            .repeats = self.api.keymap_key_repeats(map, xkb_code) != 0,
        };
        const written = self.api.state_key_get_utf8(state, xkb_code, &result.text.bytes, result.text.bytes.len);
        if (written > 0 and written < result.text.bytes.len) result.text.len = @intCast(written);
        return result;
    }
    /// A key pressed, through the Compose table: a dead key or part of a sequence types nothing yet, the end of one
    /// types its character; any other key is as it was.
    fn composeKey(context: *anyopaque, translated: keyboard.Translated) keyboard.Translated {
        const self: *Xkb = @ptrCast(@alignCast(context));
        const state = self.compose orelse return translated;
        if (self.api.compose_state_feed(state, translated.sym) == 0) return translated;
        var result = translated;
        switch (self.api.compose_state_get_status(state)) {
            composing => result.text.len = 0,
            composed => {
                const written = self.api.compose_state_get_utf8(state, &result.text.bytes, result.text.bytes.len);
                result.text.len = if (written > 0 and written < result.text.bytes.len) @intCast(written) else 0;
            },
            cancelled => {},
            else => {},
        }
        return result;
    }
};

