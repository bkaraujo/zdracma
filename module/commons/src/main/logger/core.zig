//! `Core`: the logger behind the facade. One shared instance holds the level filter and the channels, and serializes the
//! lines it delivers. A channel must not log from `write`: the lock is held.
//!
//! The memory of the scope levels and the environment arrive with `init`. Before it (and after `deinit`) the logger writes
//! to the console at the global level, and holds no memory: a scope level is `error.OutOfMemory`.

const std = @import("std");
const types = @import("logger/types.zig");
const filter_module = @import("logger/filter.zig");
const channel = @import("logger/channel.zig");
const console_channel = @import("logger/console_channel.zig");
const config = @import("logger/config.zig");

const LogLevel = types.LogLevel;
const LogFilter = filter_module.LogFilter;
const Channel = channel.Channel;

pub const message_capacity = 2048;
const line_capacity = message_capacity + 512;
pub const timestamp_length = 19;
pub const max_channels = 8;

/// `struct tm` of C on 64-bit Linux and macOS.
pub const Tm = extern struct {
    sec: c_int,
    min: c_int,
    hour: c_int,
    mday: c_int,
    mon: c_int,
    year: c_int,
    wday: c_int,
    yday: c_int,
    isdst: c_int,
    gmtoff: c_long,
    zone: ?[*:0]const u8,
};

extern "c" fn time(out: ?*i64) i64;
extern "c" fn localtime_r(seconds: *const i64, out: *Tm) ?*Tm;

pub const Core = struct {
    mutex: std.c.pthread_mutex_t = .{},
    filter: LogFilter = LogFilter.init(std.mem.Allocator.failing, .info),
    channels: [max_channels]Channel = @splat(console_channel.console),
    count: usize = 1,

    fn lock(self: *Core) void {
        _ = std.c.pthread_mutex_lock(&self.mutex);
    }

    fn unlock(self: *Core) void {
        _ = std.c.pthread_mutex_unlock(&self.mutex);
    }

    /// Takes `gpa` for the scope levels and their cache, and applies the environment over the global level in force.
    /// Scope levels of an earlier `init` are dropped.
    pub fn init(self: *Core, gpa: std.mem.Allocator) void {
        self.lock();
        defer self.unlock();
        self.replaceFilter(gpa, self.filter.global);
        self.loadEnvironment();
    }

    /// Frees what the logger holds and returns it to the state before `init`: console channel and `info`.
    pub fn deinit(self: *Core) void {
        self.lock();
        defer self.unlock();
        self.replaceFilter(std.mem.Allocator.failing, .info);
        self.channels[0] = console_channel.console;
        self.count = 1;
    }

    fn replaceFilter(self: *Core, gpa: std.mem.Allocator, global: LogLevel) void {
        self.filter.deinit();
        self.filter = LogFilter.init(gpa, global);
    }

    pub fn level(self: *Core) LogLevel {
        self.lock();
        defer self.unlock();
        return self.filter.global;
    }

    pub fn setLevel(self: *Core, desired: LogLevel) void {
        self.lock();
        defer self.unlock();
        self.filter.setGlobal(desired);
    }

    pub fn scopeLevel(self: *Core, scope: []const u8) LogLevel {
        self.lock();
        defer self.unlock();
        return self.filter.effective(scope);
    }

    pub fn setScopeLevel(self: *Core, scope: []const u8, desired: LogLevel) !void {
        self.lock();
        defer self.unlock();
        try self.filter.setScope(scope, desired);
    }

    pub fn removeScopeLevel(self: *Core, scope: []const u8) void {
        self.lock();
        defer self.unlock();
        self.filter.removeScope(scope);
    }

    pub fn clearScopeLevels(self: *Core) void {
        self.lock();
        defer self.unlock();
        self.filter.clearScopes();
    }

    /// Whether a message of `message_level` from `scope` would be emitted.
    pub fn enabled(self: *Core, message_level: LogLevel, scope: []const u8) bool {
        return message_level.reaches(self.scopeLevel(scope));
    }

    /// Adds a destination; the caller keeps it alive until `removeChannel`.
    pub fn addChannel(self: *Core, destination: Channel) error{TooManyChannels}!void {
        self.lock();
        defer self.unlock();
        if (self.count == max_channels) return error.TooManyChannels;
        self.channels[self.count] = destination;
        self.count += 1;
    }

    /// Replaces every destination by this one.
    pub fn setChannel(self: *Core, destination: Channel) void {
        self.lock();
        defer self.unlock();
        self.channels[0] = destination;
        self.count = 1;
    }

    /// Stops delivering to `destination`; one that was never added changes nothing.
    pub fn removeChannel(self: *Core, destination: Channel) void {
        self.lock();
        defer self.unlock();
        var kept: usize = 0;
        for (self.channels[0..self.count]) |existing| {
            if (existing.same(destination)) continue;
            self.channels[kept] = existing;
            kept += 1;
        }
        self.count = kept;
    }

    /// Applies the `DRACMA_LOG_LEVEL*` environment variables (see `logger/config.zig`); an invalid one is reported as a warning.
    fn loadEnvironment(self: *Core) void {
        var index: usize = 0;
        while (std.c.environ[index]) |variable| : (index += 1) self.applyVariable(std.mem.span(variable));
    }

    /// Applies one `NAME=VALUE` entry of the environment; one without `=` is skipped.
    pub fn applyVariable(self: *Core, variable: []const u8) void {
        const equals = std.mem.findScalar(u8, variable, '=') orelse return;
        const name = variable[0..equals];
        const value = variable[equals + 1 ..];
        if (config.entry(&self.filter, name, value) != .invalid) return;
        var buffer: [message_capacity]u8 = undefined;
        self.deliverLine(.warn, "logger", render(&buffer, "invalid log level in {s}: {s}", .{ name, value }));
    }

    /// Formats the line of a message and hands it to every channel.
    pub fn emit(self: *Core, message_level: LogLevel, scope: []const u8, message: []const u8) void {
        self.lock();
        defer self.unlock();
        self.deliverLine(message_level, scope, message);
    }

    fn deliverLine(self: *Core, message_level: LogLevel, scope: []const u8, message: []const u8) void {
        var stamp: [timestamp_length]u8 = undefined;
        var buffer: [line_capacity]u8 = undefined;
        const line = render(&buffer, "{s} {s}{s}\x1b[0m {s} - {s}", .{
            timestamp(&stamp), message_level.color(), message_level.label(), scope, message,
        });
        for (self.channels[0..self.count]) |destination| destination.write(line);
    }
};

/// Formats into `buffer` as a NUL-terminated string; what does not fit is cut.
pub fn render(buffer: []u8, comptime format: []const u8, args: anytype) [:0]const u8 {
    const body = buffer[0 .. buffer.len - 1];
    const written = std.fmt.bufPrint(body, format, args) catch body;
    buffer[written.len] = 0;
    return buffer[0..written.len :0];
}

fn timestamp(out: *[timestamp_length]u8) []const u8 {
    return formatMoment(time(null), out);
}

/// `seconds` since the epoch as `YYYY-MM-DD HH:MM:SS` in local time; empty when the time cannot be represented.
pub fn formatMoment(seconds: i64, out: *[timestamp_length]u8) []const u8 {
    var parts: Tm = undefined;
    const moment = localtime_r(&seconds, &parts) orelse return "";
    return std.fmt.bufPrint(out, "{d:0>4}-{d:0>2}-{d:0>2} {d:0>2}:{d:0>2}:{d:0>2}", .{
        unsigned(1900 + moment.year), unsigned(moment.mon + 1), unsigned(moment.mday),
        unsigned(moment.hour),        unsigned(moment.min),     unsigned(moment.sec),
    }) catch "";
}

/// Signed numbers print a `+` under a width; a negative one becomes a huge number that does not fit the line.
fn unsigned(value: c_int) u32 {
    return @bitCast(value);
}

var instance: Core = .{};

/// The logger of the process, with a console channel; `init` gives it memory.
pub fn shared() *Core {
    return &instance;
}
