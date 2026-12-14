//! The preferences of the screens: of the device, not of a ledger.
const std = @import("std");
const texts = @import("commons/text.zig");
const refusals = @import("refusal.zig");
const Refusal = refusals.Refusal;
const Outcome = refusals.Outcome(u8);

/// Seconds, from 1 to 60. The names are those of the Java.
pub const Setting = enum {
    DURATION_TOAST,
    DURATION_HIGHLIGHT,

    pub fn default(self: Setting) u8 {
        return switch (self) {
            .DURATION_TOAST => 3,
            .DURATION_HIGHLIGHT => 5,
        };
    }
};

pub const value_min = 1;
pub const value_max = 60;

pub const Settings = struct {
    /// Null when never set, or set to what is not a value.
    values: std.enums.EnumArray(Setting, ?u8) = .initFill(null),

    /// Takes a stored value; an invalid one is left out.
    pub fn load(self: *Settings, setting: Setting, stored: []const u8) void {
        self.values.set(setting, parse(stored));
    }
};

pub fn get(settings: *const Settings, name: []const u8) Outcome {
    const setting = std.meta.stringToEnum(Setting, name) orelse return .{ .refused = missing(name) };
    return .{ .done = settings.values.get(setting) orelse setting.default() };
}

pub fn set(settings: *Settings, name: []const u8, value: []const u8) Outcome {
    const setting = std.meta.stringToEnum(Setting, name) orelse return .{ .refused = missing(name) };
    const parsed = parse(value) orelse return .{ .refused = outOfRange(setting) };
    settings.values.set(setting, parsed);
    return .{ .done = parsed };
}

/// An integer in the range, with an optional `+` and spaces at the ends.
fn parse(value: []const u8) ?u8 {
    const stripped = texts.strip(value);
    // `parseInt` would take `_` between digits.
    if (std.mem.findScalar(u8, stripped, '_') != null) return null;
    const number = std.fmt.parseInt(i64, stripped, 10) catch return null;
    return if (number < value_min or number > value_max) null else @intCast(number);
}

fn missing(name: []const u8) Refusal {
    return Refusal.notFound("settings.not_found").with("name", .{ .text = name });
}

fn outOfRange(setting: Setting) Refusal {
    const key = switch (setting) {
        .DURATION_TOAST => "settings.DURATION_TOAST.range",
        .DURATION_HIGHLIGHT => "settings.DURATION_HIGHLIGHT.range",
    };
    return Refusal.validation(key).with("min", .{ .plain = value_min }).with("max", .{ .plain = value_max });
}
