//! `RecentChannel`: the last warnings and errors of the log, in a ring of a fixed size, for a screen that shows them.
//! Takes a line as the logger writes it (`<timestamp> <color><LEVEL>\x1b[0m <scope> - <message>`) and keeps its time
//! of day, level, scope and message, each cut to its room; the other levels are left out. Nothing is allocated: the
//! ring is part of the struct. The logger writes under its own lock; `recent` reads under the ring's, so a screen may
//! read while the program logs.
const std = @import("std");

const log_channel = @import("logger/channel.zig");
const core = @import("logger/core.zig");
const LogLevel = @import("logger/types.zig").LogLevel;

/// Lines kept: the oldest goes when one more comes.
pub const capacity = 50;
/// Bytes kept of the scope of a line.
pub const scope_max = 64;
/// Bytes kept of the message of a line.
pub const message_max = 240;

/// A line kept. Its texts are inside it, so a copy depends on nothing.
pub const Entry = struct {
    /// `HH:MM:SS`.
    time: [8]u8 = @splat(' '),
    level: LogLevel = .warn,
    scope_bytes: [scope_max]u8 = undefined,
    scope_len: usize = 0,
    message_bytes: [message_max]u8 = undefined,
    message_len: usize = 0,

    pub fn scope(self: *const Entry) []const u8 {
        return self.scope_bytes[0..self.scope_len];
    }

    pub fn message(self: *const Entry) []const u8 {
        return self.message_bytes[0..self.message_len];
    }
};

/// The ring: a line past `capacity` takes the place of the oldest.
pub const RecentChannel = struct {
    entries: [capacity]Entry = undefined,
    /// Lines kept since the start; the newest is at `(count - 1) % capacity`.
    count: usize = 0,
    lock: core.Lock = .{},

    /// The channel to give to the logger; `self` must not move while the logger holds it.
    pub fn channel(self: *RecentChannel) log_channel.Channel {
        return .{ .context = self, .write_fn = &write };
    }

    /// The lines kept, the newest first, copied into `into`; how many.
    pub fn recent(self: *RecentChannel, into: *[capacity]Entry) usize {
        self.lock.acquire();
        defer self.lock.release();
        const kept = @min(self.count, capacity);
        for (into[0..kept], 0..) |*slot, back| slot.* = self.entries[(self.count - 1 - back) % capacity];
        return kept;
    }

    fn keep(self: *RecentChannel, entry: Entry) void {
        self.lock.acquire();
        defer self.lock.release();
        self.entries[self.count % capacity] = entry;
        self.count += 1;
    }
};

fn write(context: ?*anyopaque, line: []const u8) void {
    const self: *RecentChannel = @ptrCast(@alignCast(context));
    const entry = parse(line) orelse return;
    self.keep(entry);
}

/// The warning or error of `line`; null for any other level, or a line not in the logger's form.
pub fn parse(line: []const u8) ?Entry {
    const reset = "\x1b[0m ";
    if (line.len < core.timestamp_length) return null;
    const close = std.mem.indexOf(u8, line, reset) orelse return null;
    const start = std.mem.lastIndexOfScalar(u8, line[0..close], 'm') orelse return null;
    const label = std.mem.trim(u8, line[start + 1 .. close], " ");
    const level = levelOf(label) orelse return null;
    const rest = line[close + reset.len ..];
    const dash = std.mem.indexOf(u8, rest, " - ") orelse return null;
    var entry: Entry = .{ .level = level };
    // `YYYY-MM-DD HH:MM:SS.uuuuuu`: the time of day.
    @memcpy(&entry.time, line[11..19]);
    entry.scope_len = cut(&entry.scope_bytes, rest[0..dash]);
    entry.message_len = cut(&entry.message_bytes, rest[dash + 3 ..]);
    return entry;
}

fn levelOf(label: []const u8) ?LogLevel {
    for ([_]LogLevel{ .warn, .@"error", .fatal }) |level| {
        if (std.mem.eql(u8, label, std.mem.trimEnd(u8, level.label(), " "))) return level;
    }
    return null;
}

/// Copies what fits of `text`, not splitting a character of UTF-8; how much.
fn cut(into: []u8, text: []const u8) usize {
    var len = @min(text.len, into.len);
    while (len < text.len and len > 0 and (text[len] & 0xC0) == 0x80) len -= 1;
    @memcpy(into[0..len], text[0..len]);
    return len;
}
