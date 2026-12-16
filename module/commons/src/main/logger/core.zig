//! `Core`: the logger behind the facade. One shared instance holds the level filter and the channels, and serializes the
//! lines it delivers. A channel must not log from `write`: the lock is held.
//!
//! The memory of the scope levels and the environment arrive with `init`. Before it (and after `deinit`) the logger writes
//! to the console at the global level, and holds no memory: a scope level is `error.OutOfMemory`.

const std = @import("std");
const builtin = @import("builtin");
const types = @import("logger/types.zig");
const filter_module = @import("logger/filter.zig");
const channel = @import("logger/channel.zig");
const console_channel = @import("logger/console_channel.zig");

const LogLevel = types.LogLevel;
const LogFilter = filter_module.LogFilter;
const Channel = channel.Channel;

pub const message_capacity = 2048;
const line_capacity = message_capacity + 512;
pub const timestamp_length = 26;
pub const max_channels = 8;
/// 9999-12-31 23:59:59: the last moment the line has four digits for.
const last_utc_second = 253_402_300_799;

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

const with_libc = builtin.link_libc;

/// Local time needs the C library; without it the line carries UTC.
const libc_time = if (with_libc) struct {
    extern "c" fn localtime_r(seconds: *const i64, out: *Tm) ?*Tm;
} else struct {};

/// A lock that needs neither libc nor an `Io`: it spins, then yields the thread. Held only while a line is delivered.
pub const Lock = struct {
    taken: std.atomic.Value(bool) = .init(false),

    // coverage: off
    pub fn acquire(self: *Lock) void {
        var spins: u32 = 0;
        while (self.taken.cmpxchgWeak(false, true, .acquire, .monotonic) != null) {
            spins += 1;
            if (spins < 64) std.atomic.spinLoopHint() else std.Thread.yield() catch {};
        }
    }

    pub fn release(self: *Lock) void {
        self.taken.store(false, .release);
    }
};

pub const Core = struct {
    mutex: Lock = .{},
    filter: LogFilter = LogFilter.init(std.mem.Allocator.failing, .info),
    channels: [max_channels]Channel = @splat(console_channel.console),
    count: usize = 1,

    fn lock(self: *Core) void {
        self.mutex.acquire();
    }

    fn unlock(self: *Core) void {
        self.mutex.release();
    }

    /// Takes `gpa` for the scope levels and their cache, and applies the environment over the global level in force.
    /// Scope levels of an earlier `init` are dropped.
    pub fn init(self: *Core, gpa: std.mem.Allocator) void {
        self.lock();
        defer self.unlock();
        self.replaceFilter(gpa, self.filter.global);
        if (with_libc) self.loadProcessEnvironment();
    }

    /// Applies the `DRACMA_LOG_LEVEL*` variables of `environ`: what `init` does by itself with libc, and the only way
    /// without it (pass `init.environ_map`).
    pub fn useEnvironment(self: *Core, environ: *const std.process.Environ.Map) void {
        self.lock();
        defer self.unlock();
        var entries = environ.iterator();
        while (entries.next()) |item| self.applyEntry(item.key_ptr.*, item.value_ptr.*);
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
    fn loadProcessEnvironment(self: *Core) void {
        var index: usize = 0;
        while (std.c.environ[index]) |variable| : (index += 1) self.applyVariable(std.mem.span(variable));
    }

    /// Applies one `NAME=VALUE` entry of the environment; one without `=` is skipped.
    pub fn applyVariable(self: *Core, variable: []const u8) void {
        const equals = std.mem.findScalar(u8, variable, '=') orelse return;
        self.applyEntry(variable[0..equals], variable[equals + 1 ..]);
    }

    fn applyEntry(self: *Core, name: []const u8, value: []const u8) void {
        const config = @import("logger/config.zig");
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
    const now = std.Io.Clock.real.now(std.Io.Threaded.global_single_threaded.io());
    const seconds: i64 = @intCast(@divFloor(now.nanoseconds, std.time.ns_per_s));
    const micros: u32 = @intCast(@divFloor(@mod(now.nanoseconds, std.time.ns_per_s), std.time.ns_per_us));
    return formatMoment(seconds, micros, out);
}

/// `seconds` since the epoch as `YYYY-MM-DD HH:MM:SS.uuuuuu` in local time; empty when the time cannot be represented.
pub fn formatMoment(seconds: i64, micros: u32, out: *[timestamp_length]u8) []const u8 {
    if (with_libc) return formatLocal(seconds, micros, out);
    return formatUtc(seconds, micros, out);
}

fn formatLocal(seconds: i64, micros: u32, out: *[timestamp_length]u8) []const u8 {
    var parts: Tm = undefined;
    const moment = libc_time.localtime_r(&seconds, &parts) orelse return "";
    return write(out, @bitCast(1900 + moment.year), @bitCast(moment.mon + 1), .{
        @bitCast(moment.mday), @bitCast(moment.hour), @bitCast(moment.min), @bitCast(moment.sec),
    }, micros);
}

/// The same line from the epoch, without time zones.
pub fn formatUtc(seconds: i64, micros: u32, out: *[timestamp_length]u8) []const u8 {
    if (seconds < 0 or seconds > last_utc_second) return "";
    const second: u64 = @intCast(seconds);
    const day = std.time.epoch.EpochSeconds{ .secs = second };
    const date = day.getEpochDay().calculateYearDay();
    const month = date.calculateMonthDay();
    const clock = day.getDaySeconds();
    return write(out, date.year, @intFromEnum(month.month), .{
        month.day_index + 1, clock.getHoursIntoDay(), clock.getMinutesIntoHour(), clock.getSecondsIntoMinute(),
    }, micros);
}

fn write(out: *[timestamp_length]u8, year: u32, month: u32, rest: [4]u32, micros: u32) []const u8 {
    return std.fmt.bufPrint(out, "{d:0>4}-{d:0>2}-{d:0>2} {d:0>2}:{d:0>2}:{d:0>2}.{d:0>6}", .{
        year, month, rest[0], rest[1], rest[2], rest[3], micros,
    }) catch "";
}

var instance: Core = .{};

/// The logger of the process, with a console channel; `init` gives it memory.
pub fn shared() *Core {
    return &instance;
}