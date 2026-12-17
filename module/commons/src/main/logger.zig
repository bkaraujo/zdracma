// public_functions: 21
//! Logger facade, over the shared `Core` of `logger/core.zig`.
//!
//! Each message names its scope, a dotted name such as `commons.uuid`; the level of a scope is the one of its closest
//! configured prefix, else the global one. The arguments are formatted only when the message is emitted.
//!
//!     logger.init(gpa);
//!     defer logger.deinit();
//!     logger.info("commons.uuid", "generated {d} ids", .{count});
//!     try logger.setScopeLevel("commons", .debug);

const std = @import("std");

const channel = @import("logger/channel.zig");
pub const Channel = channel.Channel;
const core = @import("logger/core.zig");
const types = @import("logger/types.zig");
pub const LogLevel = types.LogLevel;

/// Gives the logger the long-lived memory of its scope levels and reads the environment; call it from `main`.
/// Without it messages still reach the console at the global level, and `setScopeLevel` fails.
pub fn init(gpa: std.mem.Allocator) void {
    core.shared().init(gpa);
}

/// Applies the `DRACMA_LOG_LEVEL*` variables of an environment map (`init.environ_map`). Needed where there is no libc,
/// as `init` cannot read the environment then; with libc it only repeats what `init` did.
pub fn useEnvironment(environ: *const std.process.Environ.Map) void {
    core.shared().useEnvironment(environ);
}

/// Frees what `init` and the scope levels took, and returns the logger to the state before `init`.
pub fn deinit() void {
    core.shared().deinit();
}

pub fn level() LogLevel {
    return core.shared().level();
}

pub fn setLevel(desired: LogLevel) void {
    core.shared().setLevel(desired);
}

/// The level in force for a scope.
pub fn scopeLevel(scope: []const u8) LogLevel {
    return core.shared().scopeLevel(scope);
}

pub fn setScopeLevel(scope: []const u8, desired: LogLevel) !void {
    try core.shared().setScopeLevel(scope, desired);
}

pub fn removeScopeLevel(scope: []const u8) void {
    core.shared().removeScopeLevel(scope);
}

pub fn clearScopeLevels() void {
    core.shared().clearScopeLevels();
}

/// Whether a message would be emitted; check it before computing an expensive argument.
pub fn enabled(message_level: LogLevel, scope: []const u8) bool {
    return core.shared().enabled(message_level, scope);
}

/// Replaces every destination by this one.
pub fn setChannel(destination: Channel) void {
    core.shared().setChannel(destination);
}

/// Adds a destination; its owner keeps it alive until `removeChannel`.
pub fn addChannel(destination: Channel) error{TooManyChannels}!void {
    try core.shared().addChannel(destination);
}

pub fn removeChannel(destination: Channel) void {
    core.shared().removeChannel(destination);
}

pub fn log(message_level: LogLevel, scope: []const u8, comptime format: []const u8, args: anytype) void {
    const logger = core.shared();
    if (!logger.enabled(message_level, scope)) return;
    var buffer: [core.message_capacity]u8 = undefined;
    logger.emit(message_level, scope, core.render(&buffer, format, args));
}

pub fn verbose(scope: []const u8, comptime format: []const u8, args: anytype) void {
    log(.verbose, scope, format, args);
}

pub fn trace(scope: []const u8, comptime format: []const u8, args: anytype) void {
    log(.trace, scope, format, args);
}

pub fn debug(scope: []const u8, comptime format: []const u8, args: anytype) void {
    log(.debug, scope, format, args);
}

pub fn info(scope: []const u8, comptime format: []const u8, args: anytype) void {
    log(.info, scope, format, args);
}

pub fn warn(scope: []const u8, comptime format: []const u8, args: anytype) void {
    log(.warn, scope, format, args);
}

pub fn @"error"(scope: []const u8, comptime format: []const u8, args: anytype) void {
    log(.@"error", scope, format, args);
}

pub fn fatal(scope: []const u8, comptime format: []const u8, args: anytype) void {
    log(.fatal, scope, format, args);
}
