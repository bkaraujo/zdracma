//! The types of `logger/channel`: the port `Channel` and the destinations made here. The functions are in the other files of
//! the directory; a type names the ones that are its methods.
const std = @import("std");

const Lock = @import("concurrency.zig").Lock;
const channels = @import("logger/channel/channel.zig");
const files = @import("logger/channel/file.zig");
const memories = @import("logger/channel/memory.zig");
const recents = @import("logger/channel/recent.zig");
const LogLevel = @import("logger/level/types.zig").LogLevel;

/// Receives the `context` of the channel and a line without its line break, which is only valid during the call.
pub const WriteFn = *const fn (context: ?*anyopaque, line: []const u8) void;

/// A log destination, one finished line per `write`. Any type can make one: keep its state behind `context` (null when it
/// has none) and give `write` as a function. The logger does not own the channel: whoever made it keeps it alive until it
/// is removed from the logger (`logger.removeChannel`).
pub const Channel = struct {
    context: ?*anyopaque = null,
    write_fn: WriteFn,

    pub const write = channels.write;
    pub const same = channels.same;
};

/// Writes the lines to a file, without the colors of the console. Holds the open file and the `io` it is written with;
/// `close` ends it. Must not move while the logger holds `channel()`; close it after `logger.removeChannel`.
pub const FileChannel = struct {
    io: std.Io,
    file: std.Io.File,

    pub const open = files.open;
    pub const close = files.close;
    pub const channel = files.channel;
};

/// Keeps the lines it receives, for tests and for screens that show the log. Owns a copy of each line, in `gpa`, until
/// `clear` or `deinit`.
pub const MemoryChannel = struct {
    gpa: std.mem.Allocator,
    lines: std.ArrayList([]u8) = .empty,

    pub const init = memories.init;
    pub const deinit = memories.deinit;
    pub const channel = memories.channel;
    pub const count = memories.count;
    pub const line = memories.line;
    pub const clear = memories.clear;
};

/// Lines a `RecentChannel` keeps: the oldest goes when one more comes.
pub const recent_capacity = 50;
/// Bytes kept of the scope of a line.
pub const recent_scope_max = 64;
/// Bytes kept of the message of a line.
pub const recent_message_max = 240;

/// A line kept by a `RecentChannel`. Its texts are inside it, so a copy depends on nothing.
pub const RecentEntry = struct {
    /// `HH:MM:SS`.
    time: [8]u8 = @splat(' '),
    level: LogLevel = .warn,
    scope_bytes: [recent_scope_max]u8 = undefined,
    scope_len: usize = 0,
    message_bytes: [recent_message_max]u8 = undefined,
    message_len: usize = 0,

    pub const scope = recents.scope;
    pub const message = recents.message;
};

/// The last warnings and errors of the log, in a ring of a fixed size: a line past `recent_capacity` takes the place of the
/// oldest.
pub const RecentChannel = struct {
    entries: [recent_capacity]RecentEntry = undefined,
    /// Lines kept since the start; the newest is at `(count - 1) % recent_capacity`.
    count: usize = 0,
    lock: Lock = .{},

    pub const channel = recents.channel;
    pub const recent = recents.recent;
};
