//! The methods of `Args`.
const std = @import("std");

const types = @import("infrastructure/ui/platform/linux/wire/types.zig");
const Args = types.Args;
const native = types.native;

/// A descriptor argument: the next one that came beside the bytes.
pub fn fd(self: *Args) error{MissingFd}!i32 {
    const inbox = self.inbox orelse return error.MissingFd;
    return inbox.takeFd() orelse error.MissingFd;
}

pub fn uint(self: *Args) error{Truncated}!u32 {
    if (self.data.len - self.at < 4) return error.Truncated;
    defer self.at += 4;
    return std.mem.readInt(u32, self.data[self.at..][0..4], native);
}

pub fn int(self: *Args) error{Truncated}!i32 {
    return @bitCast(try self.uint());
}

/// A 24.8 fixed point number, in 1/256.
pub fn fixed(self: *Args) error{Truncated}!i32 {
    return self.int();
}

/// The text, without the closing NUL.
pub fn string(self: *Args) error{ Truncated, Malformed }![]const u8 {
    const bytes = try self.array();
    if (bytes.len == 0 or bytes[bytes.len - 1] != 0) return error.Malformed;
    return bytes[0 .. bytes.len - 1];
}

/// The bytes, without the padding.
pub fn array(self: *Args) error{Truncated}![]const u8 {
    const len = try self.uint();

    const wire = @import("infrastructure/ui/platform/linux/wire/wire.zig");
    const total = @as(usize, len) + wire.padding(len);
    if (self.data.len - self.at < total) return error.Truncated;
    defer self.at += total;
    return self.data[self.at..][0..len];
}
