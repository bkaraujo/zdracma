//! The functions of `RecentChannel`: the last warnings and errors of the log, in a ring of a fixed size, for a screen that
//! shows them. Takes a line as the logger writes it (`<timestamp> <color><LEVEL>\x1b[0m <scope> - <message>`) and keeps its
//! time of day, level, scope and message, each cut to its room; the other levels are left out. Nothing is allocated: the
//! ring is part of the struct. The logger writes under its own lock; `recent` reads under the ring's, so a screen may
//! read while the program logs.
const std = @import("std");

const types = @import("logger/channel/types.zig");
const LogLevel = @import("logger/level/types.zig").LogLevel;

pub fn scope(self: *const types.RecentEntry) []const u8 {
    return self.scope_bytes[0..self.scope_len];
}

pub fn message(self: *const types.RecentEntry) []const u8 {
    return self.message_bytes[0..self.message_len];
}

/// The channel to give to the logger; `self` must not move while the logger holds it.
pub fn channel(self: *types.RecentChannel) types.Channel {
    return .{ .context = self, .write_fn = &write };
}

/// The lines kept, the newest first, copied into `into`; how many.
pub fn recent(self: *types.RecentChannel, into: *[types.recent_capacity]types.RecentEntry) usize {
    self.lock.acquire();
    defer self.lock.release();
    const kept = @min(self.count, types.recent_capacity);
    for (into[0..kept], 0..) |*slot, back| slot.* = self.entries[(self.count - 1 - back) % types.recent_capacity];
    return kept;
}

fn write(context: ?*anyopaque, line: []const u8) void {
    const self: *types.RecentChannel = @ptrCast(@alignCast(context));
    const entry = parse(line) orelse return;
    keep(self, entry);
}

fn keep(self: *types.RecentChannel, entry: types.RecentEntry) void {
    self.lock.acquire();
    defer self.lock.release();
    self.entries[self.count % types.recent_capacity] = entry;
    self.count += 1;
}

/// The warning or error of `line`; null for any other level, or a line not in the logger's form.
pub fn parse(line: []const u8) ?types.RecentEntry {
    const timestamp_length = @import("logger/core/types.zig").timestamp_length;
    const reset = "\x1b[0m ";
    if (line.len < timestamp_length) return null;
    const close = std.mem.indexOf(u8, line, reset) orelse return null;
    const start = std.mem.lastIndexOfScalar(u8, line[0..close], 'm') orelse return null;
    const label = std.mem.trim(u8, line[start + 1 .. close], " ");
    const level = levelOf(label) orelse return null;
    const rest = line[close + reset.len ..];
    const dash = std.mem.indexOf(u8, rest, " - ") orelse return null;
    var entry: types.RecentEntry = .{ .level = level };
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
