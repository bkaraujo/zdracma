//! `ObjectPool` settings and where they come from: defaults, then the environment, then whatever the caller sets.
//!
//!     DRACMA_POOL_MAX_SIZE=20             every pool
//!     DRACMA_POOL_MAIN_MAX_SIZE=40        the pool named `main` (wins over the line above)
//!
//! Fields: `MIN_IDLE`, `MAX_SIZE`, `ACQUIRE_TIMEOUT_MS`, `IDLE_TIMEOUT_MS`, `MAX_LIFETIME_MS`, `VALIDATE_ON_ACQUIRE`,
//! `LEASE_TIMEOUT_MS`, `MAINTENANCE_INTERVAL_MS`. Times of 0 switch the limit off (the interval is at least 1 ms).
//! An invalid value is reported as a warning and ignored.
const std = @import("std");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.concurrency";

/// What the variables of the pools start with; the name of the pool, if any, and the field follow.
pub const prefix = "DRACMA_POOL_";

/// The fields of `Settings` that can be set by name; in upper case, the end of their variables.
const field_names = .{
    "min_idle",            "max_size",         "acquire_timeout_ms",      "idle_timeout_ms", "max_lifetime_ms",
    "validate_on_acquire", "lease_timeout_ms", "maintenance_interval_ms",
};

/// The limits of a pool, with their defaults; the times are in milliseconds.
pub const Settings = extern struct {
    /// Objects `maintain` keeps ready while the pool is idle.
    min_idle: u32 = 0,
    /// Objects alive at once, lent or idle.
    max_size: u32 = 10,
    /// How long `acquire` waits for a free object.
    acquire_timeout_ms: u32 = 30_000,
    /// An object idle for longer than this is closed instead of lent, unless it is one of the `min_idle` kept open.
    idle_timeout_ms: u32 = 600_000,
    /// An object older than this is closed instead of lent.
    max_lifetime_ms: u32 = 1_800_000,
    /// Ask the factory whether an idle object still works before lending it.
    validate_on_acquire: bool = true,
    /// An object lent for longer than this is reported.
    lease_timeout_ms: u32 = 60_000,
    /// How often the pool is looked after (`maintain` and `checkLeases`).
    maintenance_interval_ms: u32 = 1000,

    /// A usable copy: at least one object, and no more idle ones than the pool can hold.
    pub fn normalized(self: Settings) Settings {
        var out = self;
        out.max_size = @max(self.max_size, 1);
        out.min_idle = @min(self.min_idle, out.max_size);
        out.maintenance_interval_ms = @max(self.maintenance_interval_ms, 1);
        return out;
    }

    /// Sets the field `field` (any case) from `value`; false when the field is unknown or the value does not fit it.
    pub fn set(self: *Settings, field: []const u8, value: []const u8) bool {
        inline for (field_names) |known| {
            if (std.ascii.eqlIgnoreCase(known, field)) {
                const parsed = parse(@TypeOf(@field(self, known)), value) orelse return false;
                @field(self, known) = parsed;
                return true;
            }
        }
        return false;
    }

    /// Defaults overridden by the `DRACMA_POOL_*` variables; `name` picks the ones of one pool too.
    pub fn fromEnvironment(name: []const u8) Settings {
        return (Settings{}).overridden(name);
    }

    /// These settings overridden by the `DRACMA_POOL_*` variables; `name` picks the ones of one pool too.
    pub fn overridden(self: Settings, name: []const u8) Settings {
        var out = self;
        inline for (field_names) |field| {
            applyVariable(&out, "", field);
            applyVariable(&out, name, field);
        }
        return out.normalized();
    }
};

fn parse(comptime T: type, text: []const u8) ?T {
    if (T == bool) return parseBool(text);
    return std.fmt.parseInt(T, text, 10) catch null;
}

fn parseBool(text: []const u8) ?bool {
    const truthy = [_][]const u8{ "true", "1", "yes", "on" };
    const falsy = [_][]const u8{ "false", "0", "no", "off" };
    for (truthy) |word| if (std.ascii.eqlIgnoreCase(word, text)) return true;
    for (falsy) |word| if (std.ascii.eqlIgnoreCase(word, text)) return false;
    return null;
}

/// The variable of a field: `DRACMA_POOL_<FIELD>`, or `DRACMA_POOL_<NAME>_<FIELD>` for a named pool; empty if it does not fit.
pub fn variable(out: []u8, name: []const u8, field: []const u8) [:0]const u8 {
    const separator: usize = if (name.len == 0) 0 else 1;
    const length = prefix.len + name.len + separator + field.len;
    if (length >= out.len) return "";
    @memcpy(out[0..prefix.len], prefix);
    var at: usize = prefix.len;
    for (name) |letter| {
        out[at] = if (std.ascii.isAlphanumeric(letter)) std.ascii.toUpper(letter) else '_';
        at += 1;
    }
    if (separator == 1) {
        out[at] = '_';
        at += 1;
    }
    for (field) |letter| {
        out[at] = std.ascii.toUpper(letter);
        at += 1;
    }
    out[at] = 0;
    return out[0..at :0];
}

fn applyVariable(settings: *Settings, name: []const u8, field: []const u8) void {
    var buffer: [128]u8 = undefined;
    const key = variable(&buffer, name, field);
    if (key.len == 0) return;
    const value = std.c.getenv(key.ptr) orelse return;
    if (settings.set(field, std.mem.span(value))) return;

    const logger = @import("logger.zig");
    logger.warn(module_name, "invalid pool setting {s}={s}", .{ key, value });
}
