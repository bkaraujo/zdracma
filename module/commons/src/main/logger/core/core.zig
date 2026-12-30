//! The functions of `Core`, the logger behind `logger.zig`. One shared instance holds the level filter and the channels, and
//! serializes the lines it delivers. A channel must not log from `write`: the lock of the delivery is held.
//!
//! The memory of the scope levels and the environment arrive with `init`. Before it (and after `deinit`) the logger writes
//! to the console at the global level, and holds no memory: a scope level is `error.OutOfMemory`.
const std = @import("std");
const with_libc = @import("builtin").link_libc;

const Channel = @import("logger/channel/types.zig").Channel;
const lines = @import("logger/core/line.zig");
const types = @import("logger/core/types.zig");
const LogLevel = @import("logger/level/types.zig").LogLevel;

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.logger.core";

/// The only `Core` of the program, reached by `shared`.
var instance: types.Core = .{};

/// The logger of the process, with a console channel; `init` gives it memory.
pub fn shared() *types.Core {
    return &instance;
}

/// Takes `mutex` once no line is on its way: a channel taken out is then no longer in use.
fn halt(self: *types.Core) void {
    self.delivery.acquire();
    self.mutex.acquire();
}

fn proceed(self: *types.Core) void {
    self.mutex.release();
    self.delivery.release();
}

/// Takes `gpa` for the scope levels and their cache, and applies the environment over the global level in force.
/// Scope levels of an earlier `init` are dropped.
pub fn init(self: *types.Core, gpa: std.mem.Allocator) void {
    halt(self);
    defer proceed(self);
    replaceFilter(self, gpa, self.filter.global);
    if (with_libc) loadProcessEnvironment(self);
}

/// Applies the `DRACMA_LOG_LEVEL*` variables of `environ`: what `init` does by itself with libc, and the only way
/// without it (pass `init.environ_map`).
pub fn useEnvironment(self: *types.Core, environ: *const std.process.Environ.Map) void {
    halt(self);
    defer proceed(self);
    var entries = environ.iterator();
    while (entries.next()) |item| applyEntry(self, item.key_ptr.*, item.value_ptr.*);
}

/// Frees what the logger holds and returns it to the state before `init`: console channel and `info`.
pub fn deinit(self: *types.Core) void {
    halt(self);
    defer proceed(self);
    replaceFilter(self, std.mem.Allocator.failing, .info);

    const console = @import("logger/channel/console.zig").console;
    self.channels[0] = console;
    self.count = 1;
}

fn replaceFilter(self: *types.Core, gpa: std.mem.Allocator, global: LogLevel) void {
    self.filter.deinit();

    const LogFilter = @import("logger/filter/types.zig").LogFilter;
    self.filter = LogFilter.init(gpa, global);
}

pub fn level(self: *types.Core) LogLevel {
    self.mutex.acquire();
    defer self.mutex.release();
    return self.filter.global;
}

pub fn setLevel(self: *types.Core, desired: LogLevel) void {
    self.mutex.acquire();
    defer self.mutex.release();
    self.filter.setGlobal(desired);
}

pub fn scopeLevel(self: *types.Core, scope: []const u8) LogLevel {
    self.mutex.acquire();
    defer self.mutex.release();
    return self.filter.effective(scope);
}

pub fn setScopeLevel(self: *types.Core, scope: []const u8, desired: LogLevel) !void {
    self.mutex.acquire();
    defer self.mutex.release();
    try self.filter.setScope(scope, desired);
}

pub fn removeScopeLevel(self: *types.Core, scope: []const u8) void {
    self.mutex.acquire();
    defer self.mutex.release();
    self.filter.removeScope(scope);
}

pub fn clearScopeLevels(self: *types.Core) void {
    self.mutex.acquire();
    defer self.mutex.release();
    self.filter.clearScopes();
}

/// Whether a message of `message_level` from `scope` would be emitted.
pub fn enabled(self: *types.Core, message_level: LogLevel, scope: []const u8) bool {
    return message_level.reaches(self.scopeLevel(scope));
}

/// Adds a destination; the caller keeps it alive until `removeChannel`.
pub fn addChannel(self: *types.Core, destination: Channel) error{TooManyChannels}!void {
    halt(self);
    defer proceed(self);
    if (self.count == types.max_channels) return error.TooManyChannels;
    self.channels[self.count] = destination;
    self.count += 1;
}

/// Replaces every destination by this one.
pub fn setChannel(self: *types.Core, destination: Channel) void {
    halt(self);
    defer proceed(self);
    self.channels[0] = destination;
    self.count = 1;
}

/// Stops delivering to `destination`; one that was never added changes nothing.
pub fn removeChannel(self: *types.Core, destination: Channel) void {
    halt(self);
    defer proceed(self);
    var kept: usize = 0;
    for (self.channels[0..self.count]) |existing| {
        if (existing.same(destination)) continue;
        self.channels[kept] = existing;
        kept += 1;
    }
    self.count = kept;
}

/// Applies the `DRACMA_LOG_LEVEL*` environment variables (see `logger/filter/config.zig`); an invalid one is reported as a
/// warning.
fn loadProcessEnvironment(self: *types.Core) void {
    var index: usize = 0;
    while (std.c.environ[index]) |variable| : (index += 1) self.applyVariable(std.mem.span(variable));
}

/// Applies one `NAME=VALUE` entry of the environment; one without `=` is skipped.
pub fn applyVariable(self: *types.Core, variable: []const u8) void {
    const equals = std.mem.findScalar(u8, variable, '=') orelse return;
    applyEntry(self, variable[0..equals], variable[equals + 1 ..]);
}

fn applyEntry(self: *types.Core, name: []const u8, value: []const u8) void {
    const config = @import("logger/filter/config.zig");
    if (config.entry(&self.filter, name, value) != .invalid) return;
    var buffer: [types.message_capacity]u8 = undefined;
    deliverLine(self, .warn, module_name, lines.render(&buffer, "invalid log level in {s}: {s}", .{ name, value }));
}

/// Formats the line of a message and hands it to every channel.
pub fn emit(self: *types.Core, message_level: LogLevel, scope: []const u8, message: []const u8) void {
    // Not `mutex`: the levels stay free to be asked while the line goes out. The channels change under both.
    self.delivery.acquire();
    defer self.delivery.release();
    deliverLine(self, message_level, scope, message);
}

fn deliverLine(self: *types.Core, message_level: LogLevel, scope: []const u8, message: []const u8) void {
    var stamp: [types.timestamp_length]u8 = undefined;
    var buffer: [types.line_capacity]u8 = undefined;
    const line = lines.render(&buffer, "{s} {s}{s}\x1b[0m {s} - {s}", .{
        lines.timestamp(&stamp), message_level.color(), message_level.label(), scope, message,
    });
    for (self.channels[0..self.count]) |destination| destination.write(line);
}
