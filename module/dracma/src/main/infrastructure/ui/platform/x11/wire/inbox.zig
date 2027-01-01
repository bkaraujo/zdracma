//! The methods of `Inbox`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("infrastructure/ui/platform/x11/wire/types.zig");
const Inbox = types.Inbox;

pub fn deinit(self: *Inbox) void {
    self.bytes.deinit(self.gpa);
}

/// Drops what `next` already gave.
pub fn feed(self: *Inbox, more: []const u8) Allocator.Error!void {
    const rest = self.bytes.items.len - self.head;
    std.mem.copyForwards(u8, self.bytes.items[0..rest], self.bytes.items[self.head..]);
    self.bytes.shrinkRetainingCapacity(rest);
    self.head = 0;
    try self.bytes.appendSlice(self.gpa, more);
}

/// The next whole message (the setup's answer, an event, an error or a reply), valid until the next `feed`; null
/// when it has not all arrived.
pub fn next(self: *Inbox) ?[]const u8 {
    const pending = self.bytes.items[self.head..];
    const size = sizeOf(self, pending) orelse return null;
    if (pending.len < size) return null;
    self.head += size;
    self.setup_done = true;
    return pending[0..size];
}

/// Null when not even the part that says the size has come.
fn sizeOf(self: *const Inbox, pending: []const u8) ?usize {
    const wire = @import("infrastructure/ui/platform/x11/wire/wire.zig");
    if (!self.setup_done) {
        if (pending.len < 8) return null;
        return 8 + @as(usize, wire.read16(pending, 6)) * 4;
    }
    if (pending.len < 32) return null;
    const kind = pending[0] & 0x7f;
    if (kind != 1 and kind != 35) return 32;
    return 32 + @as(usize, wire.read32(pending, 4)) * 4;
}
