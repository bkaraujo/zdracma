//! The methods of `Inbox`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("infrastructure/ui/platform/linux/wire/types.zig");
const Inbox = types.Inbox;
const Message = types.Message;
const native = types.native;

/// Bytes before the arguments of a message: the object id, then the size and the opcode.
pub const header_size = 8;

/// Descriptors still here are the owner's to close (`drain`).
pub fn deinit(self: *Inbox) void {
    self.bytes.deinit(self.gpa);
    self.fds.deinit(self.gpa);
}

/// Descriptors received, for the messages that carry them.
pub fn feedFds(self: *Inbox, fds: []const i32) Allocator.Error!void {
    try self.fds.appendSlice(self.gpa, fds);
}

/// The next descriptor received, in order; null when none is left.
pub fn takeFd(self: *Inbox) ?i32 {
    if (self.fds.items.len == 0) return null;
    return self.fds.orderedRemove(0);
}

/// Drops what `next` already gave.
pub fn feed(self: *Inbox, data: []const u8) Allocator.Error!void {
    const rest = self.bytes.items.len - self.head;
    std.mem.copyForwards(u8, self.bytes.items[0..rest], self.bytes.items[self.head..]);
    self.bytes.shrinkRetainingCapacity(rest);
    self.head = 0;
    try self.bytes.appendSlice(self.gpa, data);
}

/// The next whole message; null when it has not all arrived. A size that is not a word, or is less than the
/// header, cannot be recovered from: `Malformed`.
pub fn next(self: *Inbox) error{Malformed}!?Message {
    const pending = self.bytes.items[self.head..];
    if (pending.len < header_size) return null;
    const object = std.mem.readInt(u32, pending[0..4], native);
    const second = std.mem.readInt(u32, pending[4..8], native);
    const size: usize = second >> 16;
    if (size < header_size or size % 4 != 0) return error.Malformed;
    if (pending.len < size) return null;
    self.head += size;
    return .{ .object = object, .opcode = @intCast(second & 0xFFFF), .body = pending[header_size..size] };
}
