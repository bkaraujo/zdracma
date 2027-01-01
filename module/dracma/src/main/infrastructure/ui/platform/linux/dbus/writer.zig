//! The methods of `Writer`.
const std = @import("std");

const dbus_types = @import("infrastructure/ui/platform/linux/dbus/types.zig");
const Error = dbus_types.Error;
const Writer = dbus_types.Writer;

pub fn pad(self: *Writer, alignment: usize) Error!void {
    while (self.at % alignment != 0) try byte(self, 0);
}

pub fn byte(self: *Writer, value: u8) Error!void {
    if (self.at >= self.bytes.len) return error.Overflow;
    self.bytes[self.at] = value;
    self.at += 1;
}

pub fn int(self: *Writer, value: u32) Error!void {
    try pad(self, 4);
    for (std.mem.toBytes(std.mem.nativeToLittle(u32, value))) |b| try byte(self, b);
}

/// `s` and `o`: the length, the bytes and a NUL.
pub fn string(self: *Writer, text: []const u8) Error!void {
    try int(self, @intCast(text.len));
    for (text) |b| try byte(self, b);
    try byte(self, 0);
}

/// `g`: the length in a byte, the bytes and a NUL.
fn signature(self: *Writer, text: []const u8) Error!void {
    try byte(self, @intCast(text.len));
    for (text) |b| try byte(self, b);
    try byte(self, 0);
}

/// A field of the header: its code, then a variant of one type.
pub fn field(self: *Writer, code: u8, kind: u8, text: []const u8) Error!void {
    try pad(self, 8);
    try byte(self, code);
    try signature(self, &[_]u8{kind});
    if (kind == 'g') try signature(self, text) else try string(self, text);
}

pub fn put(self: *Writer, at: usize, value: u32) void {
    std.mem.writeInt(u32, self.bytes[at..][0..4], value, .little);
}
