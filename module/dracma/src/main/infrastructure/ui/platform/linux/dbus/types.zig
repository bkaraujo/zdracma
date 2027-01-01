//! The types of `platform/linux/dbus`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const dbus = @import("infrastructure/ui/platform/linux/dbus/dbus.zig");
const writer = @import("infrastructure/ui/platform/linux/dbus/writer.zig");

/// `Overflow`: the message does not fit where it is written; `Invalid`: what was read is not what this file knows.
pub const Error = error{ Overflow, Invalid };

/// A message of `call`: where it goes and what it calls; `arguments` are strings (signature `s…`).
pub const Call = struct {
    serial: u32,
    destination: []const u8,
    path: []const u8,
    interface: []const u8,
    member: []const u8,
    arguments: []const []const u8 = &.{},
};

/// Writes a message into `bytes`, which is the caller's; alignment counts from its start.
pub const Writer = struct {
    bytes: []u8,
    at: usize = 0,

    pub const pad = writer.pad;
    pub const byte = writer.byte;
    pub const int = writer.int;
    pub const string = writer.string;
    pub const field = writer.field;
    pub const put = writer.put;
};

/// A message read: its type (2 a return, 3 an error), the serial it answers (0 for none) and its body.
pub const Message = struct { kind: u8, reply_to: u32, signature: []const u8, body: []const u8, size: usize };

/// Reads a message, or its body, from `bytes`; what it gives as text points into them.
pub const Reader = struct {
    bytes: []const u8,
    at: usize = 0,

    pub const pad = dbus.pad;
    pub const byte = dbus.byte;
    pub const int = dbus.int;
    pub const take = dbus.take;
};

/// The value of a field of the header.
pub const Value = union(enum) { number: u32, text: []const u8 };
