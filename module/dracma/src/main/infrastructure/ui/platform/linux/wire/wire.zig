//! The functions of `platform/linux/wire`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("infrastructure/ui/platform/linux/wire/types.zig");
const Array = types.Array;
const Fd = types.Fd;
const Outbox = types.Outbox;
const native = types.native;

/// The size field has 16 bits.
pub const max_message = std.math.maxInt(u16);

pub fn deinit(self: *Outbox) void {
    self.bytes.deinit(self.gpa);
    self.fds.deinit(self.gpa);
}

/// Empty after a send.
pub fn clear(self: *Outbox) void {
    self.bytes.clearRetainingCapacity();
    self.fds.clearRetainingCapacity();
}

/// A whole request: `args` is a tuple of `u32` (also objects and new ids), `i32`, `[]const u8` (a string), `Array` and `Fd`.
pub fn send(self: *Outbox, object: u32, opcode: u16, args: anytype) (error{TooLong} || Allocator.Error)!void {
    self.start = self.bytes.items.len;
    try word(self, object);
    try word(self, opcode);
    const info = @typeInfo(@TypeOf(args)).@"struct";
    inline for (info.field_names, info.field_types) |name, kind| {
        const value = @field(args, name);
        switch (kind) {
            i32 => try word(self, @bitCast(value)),
            []const u8 => try string(self, value),
            Fd => try self.fds.append(self.gpa, value.fd),
            Array => try array(self, value.bytes),
            else => try word(self, value),
        }
    }
    const size = self.bytes.items.len - self.start;
    if (size > max_message) {
        self.bytes.shrinkRetainingCapacity(self.start);
        return error.TooLong;
    }
    const header = self.bytes.items[self.start + 4 ..][0..4];
    std.mem.writeInt(u32, header, @intCast(size << 16 | opcode), native);
}

fn word(self: *Outbox, value: u32) Allocator.Error!void {
    var buffer: [4]u8 = undefined;
    std.mem.writeInt(u32, &buffer, value, native);
    try self.bytes.appendSlice(self.gpa, &buffer);
}

fn array(self: *Outbox, bytes: []const u8) Allocator.Error!void {
    try word(self, @intCast(bytes.len));
    try self.bytes.appendSlice(self.gpa, bytes);
    try self.bytes.appendNTimes(self.gpa, 0, padding(bytes.len));
}

/// Length with the closing NUL, the text, the NUL and zeros up to a word.
fn string(self: *Outbox, text: []const u8) Allocator.Error!void {
    try word(self, @intCast(text.len + 1));
    try self.bytes.appendSlice(self.gpa, text);
    try self.bytes.appendNTimes(self.gpa, 0, padding(text.len + 1) + 1);
}

/// Zeros after `len` bytes to reach a whole word.
pub fn padding(len: usize) usize {
    return (4 - len % 4) % 4;
}
