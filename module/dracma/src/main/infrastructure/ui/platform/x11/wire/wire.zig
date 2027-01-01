//! The functions of `platform/x11/wire`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("infrastructure/ui/platform/x11/wire/types.zig");
const Outbox = types.Outbox;

const native = @import("builtin").cpu.arch.endian();

/// Zeros after `len` bytes to reach a whole word.
pub fn padding(len: usize) usize {
    return (4 - len % 4) % 4;
}

pub fn read16(bytes: []const u8, at: usize) u16 {
    return std.mem.readInt(u16, bytes[at..][0..2], native);
}

pub fn read32(bytes: []const u8, at: usize) u32 {
    return std.mem.readInt(u32, bytes[at..][0..4], native);
}

pub fn readSigned16(bytes: []const u8, at: usize) i16 {
    return @bitCast(read16(bytes, at));
}

pub fn deinit(self: *Outbox) void {
    self.bytes.deinit(self.gpa);
    self.fds.deinit(self.gpa);
}

/// Empty after a send.
pub fn clear(self: *Outbox) void {
    self.bytes.clearRetainingCapacity();
    self.fds.clearRetainingCapacity();
}

/// Opens a request: its sequence number. Its fields follow (`card*`, `data`), then `end`.
pub fn begin(self: *Outbox, opcode: u8, detail: u8) Allocator.Error!u16 {
    self.start = self.bytes.items.len;
    try self.bytes.appendSlice(self.gpa, &.{ opcode, detail, 0, 0 });
    self.sequence +%= 1;
    return self.sequence;
}

pub fn card8(self: *Outbox, value: u8) Allocator.Error!void {
    try self.bytes.append(self.gpa, value);
}

pub fn card16(self: *Outbox, value: u16) Allocator.Error!void {
    var buffer: [2]u8 = undefined;
    std.mem.writeInt(u16, &buffer, value, native);
    try self.bytes.appendSlice(self.gpa, &buffer);
}

pub fn card32(self: *Outbox, value: u32) Allocator.Error!void {
    var buffer: [4]u8 = undefined;
    std.mem.writeInt(u32, &buffer, value, native);
    try self.bytes.appendSlice(self.gpa, &buffer);
}

/// Bytes and the zeros up to a word.
pub fn data(self: *Outbox, bytes: []const u8) Allocator.Error!void {
    try self.bytes.appendSlice(self.gpa, bytes);
    try self.bytes.appendNTimes(self.gpa, 0, padding(bytes.len));
}

/// Closes the request: pads it and writes its length. `TooLong` (and nothing written) past `max_words`.
pub fn end(self: *Outbox, max_words: u32) (error{TooLong} || Allocator.Error)!void {
    try self.bytes.appendNTimes(self.gpa, 0, padding(self.bytes.items.len - self.start));
    const words = (self.bytes.items.len - self.start) / 4;
    if (words > max_words or words > std.math.maxInt(u16)) {
        self.bytes.shrinkRetainingCapacity(self.start);
        self.sequence -%= 1;
        return error.TooLong;
    }
    std.mem.writeInt(u16, self.bytes.items[self.start + 2 ..][0..2], @intCast(words), native);
}

/// A descriptor sent with the request (MIT-SHM's memory).
pub fn fd(self: *Outbox, value: i32) Allocator.Error!void {
    try self.fds.append(self.gpa, value);
}
