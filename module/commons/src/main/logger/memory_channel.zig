//! `MemoryChannel`: keeps the lines it receives, for tests and for screens that show the log.

const std = @import("std");

const log_channel = @import("logger/channel.zig");

/// Owns a copy of each line, in `gpa`, until `clear` or `deinit`.
pub const MemoryChannel = struct {
    gpa: std.mem.Allocator,
    lines: std.ArrayList([]u8) = .empty,

    pub fn init(gpa: std.mem.Allocator) MemoryChannel {
        return .{ .gpa = gpa };
    }

    pub fn deinit(self: *MemoryChannel) void {
        self.clear();
        self.lines.deinit(self.gpa);
    }

    /// The channel to give to the logger; `self` must not move while the logger holds it.
    pub fn channel(self: *MemoryChannel) log_channel.Channel {
        return .{ .context = self, .write_fn = &write };
    }

    pub fn count(self: *const MemoryChannel) usize {
        return self.lines.items.len;
    }

    /// The line at `index`, or an empty string when there is none.
    pub fn line(self: *const MemoryChannel, index: usize) []const u8 {
        if (index >= self.lines.items.len) return "";
        return self.lines.items[index];
    }

    pub fn clear(self: *MemoryChannel) void {
        for (self.lines.items) |kept| self.gpa.free(kept);
        self.lines.clearRetainingCapacity();
    }
};

/// A line that cannot be kept for lack of memory is dropped: the log must not fail the program.
fn write(context: ?*anyopaque, text: []const u8) void {
    const self: *MemoryChannel = @ptrCast(@alignCast(context));
    const owned = self.gpa.dupe(u8, text) catch return;
    self.lines.append(self.gpa, owned) catch self.gpa.free(owned);
}
