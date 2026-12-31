//! The preferences of the screens: of the user, not of a ledger. The device keeps them too, for before Entrar.
const std = @import("std");
const Allocator = std.mem.Allocator;

const refusals = @import("domain/shared.zig").refusal;
const Refusal = refusals.Refusal;

const Outcome = refusals.Outcome(u8);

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

    pub fn default(self: Setting) u8 {
        return switch (self) {
            .DURATION_TOAST => 3,
            .DURATION_HIGHLIGHT => 5,
            .TOAST_POSITION => 6,
            .TOAST_LIMIT => 3,
            .SCROLL_FACTOR => 1,
            .FONT_SIDE, .FONT_SCREENS => 14,
        };
    }

    /// The lowest and the highest value.
    pub fn range(self: Setting) [2]u8 {
        return switch (self) {
            .DURATION_TOAST, .DURATION_HIGHLIGHT => .{ 1, 60 },
            .TOAST_POSITION => .{ 1, 6 },
            .TOAST_LIMIT => .{ 1, 5 },
            .SCROLL_FACTOR => .{ 1, 10 },
            .FONT_SIDE, .FONT_SCREENS => .{ 10, 24 },
        };
    }
};

/// The preferences the user set; `of` gives the default of the others.
pub const Settings = struct {
    /// Null when never set, or set to what is not a value.
    values: std.enums.EnumArray(Setting, ?u8) = .initFill(null),

    /// Takes a stored value; an invalid one is left out.
    pub fn load(self: *Settings, setting: Setting, stored: []const u8) void {
        self.values.set(setting, parse(setting, stored));
    }

    /// The value in use: the default when never set.
    pub fn of(self: *const Settings, setting: Setting) u8 {
        return self.values.get(setting) orelse setting.default();
    }

    /// The value `by` away from the one in use, up to the end of its range.
    pub fn stepped(self: *const Settings, setting: Setting, by: i32) u8 {
        const bounds = setting.range();
        return @intCast(std.math.clamp(@as(i64, self.of(setting)) + by, bounds[0], bounds[1]));
    }
};

pub fn get(settings: *const Settings, name: []const u8) Outcome {
    const setting = std.meta.stringToEnum(Setting, name) orelse return .{ .refused = missing(name) };
    return .{ .done = settings.of(setting) };
}

pub fn set(settings: *Settings, name: []const u8, value: []const u8) Outcome {
    const setting = std.meta.stringToEnum(Setting, name) orelse return .{ .refused = missing(name) };
    const parsed = parse(setting, value) orelse return .{ .refused = outOfRange(setting) };
    settings.values.set(setting, parsed);
    return .{ .done = parsed };
}

/// `given` as the account keeps it, or why not. The value is written in `scratch`.
pub fn checked(scratch: Allocator, given: Named) Allocator.Error!refusals.Outcome(Named) {
    if (std.mem.eql(u8, given.name, scheme_name)) {
        const scheme = std.meta.stringToEnum(Scheme, given.value) orelse return .{ .refused = Refusal.validation("settings.THEME.invalid") };
        return .{ .done = .{ .name = scheme_name, .value = @tagName(scheme) } };
    }
    var settings: Settings = .{};
    return switch (set(&settings, given.name, given.value)) {
        .refused => |refused| .{ .refused = refused },
        .done => |value| .{ .done = .{ .name = given.name, .value = try std.fmt.allocPrint(scratch, "{d}", .{value}) } },
    };
}

/// An integer in the setting's range, with an optional `+` and spaces at the ends.
fn parse(setting: Setting, value: []const u8) ?u8 {
    const texts = @import("commons/text.zig");
    const stripped = texts.strip(value);
    // `parseInt` would take `_` between digits.
    if (std.mem.findScalar(u8, stripped, '_') != null) return null;
    const number = std.fmt.parseInt(i64, stripped, 10) catch return null;
    const bounds = setting.range();
    return if (number < bounds[0] or number > bounds[1]) null else @intCast(number);
}

fn missing(name: []const u8) Refusal {
    return Refusal.notFound("settings.not_found").with("name", .{ .text = name });
}

fn outOfRange(setting: Setting) Refusal {
    const key = switch (setting) {
        .DURATION_TOAST => "settings.DURATION_TOAST.range",
        .DURATION_HIGHLIGHT => "settings.DURATION_HIGHLIGHT.range",
        .TOAST_POSITION => "settings.TOAST_POSITION.range",
        .TOAST_LIMIT => "settings.TOAST_LIMIT.range",
        .SCROLL_FACTOR => "settings.SCROLL_FACTOR.range",
        .FONT_SIDE => "settings.FONT_SIDE.range",
        .FONT_SCREENS => "settings.FONT_SCREENS.range",
    };
    const bounds = setting.range();
    return Refusal.validation(key).with("min", .{ .plain = bounds[0] }).with("max", .{ .plain = bounds[1] });
}
