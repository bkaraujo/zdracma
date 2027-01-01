//! The types of `platform/linux/wire`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const args_of = @import("infrastructure/ui/platform/linux/wire/args.zig");
const inboxs = @import("infrastructure/ui/platform/linux/wire/inbox.zig");
const wire = @import("infrastructure/ui/platform/linux/wire/wire.zig");

/// A file descriptor argument: it is not written in the bytes, it is handed to the system with them.
pub const Fd = struct { fd: i32 };

/// An array argument: its length, the bytes and the padding.
pub const Array = struct { bytes: []const u8 };

/// The requests waiting to be sent, and the descriptors that go with them.
pub const Outbox = struct {
    gpa: Allocator,
    bytes: std.ArrayList(u8) = .empty,
    fds: std.ArrayList(i32) = .empty,
    start: usize = 0,

    pub const deinit = wire.deinit;
    pub const clear = wire.clear;
    pub const send = wire.send;
};

pub const native = @import("builtin").cpu.arch.endian();

/// One message read: its arguments are valid until the next `feed`.
pub const Message = struct { object: u32, opcode: u16, body: []const u8 };

/// The bytes received that no message has used yet, and the descriptors that came with them.
pub const Inbox = struct {
    gpa: Allocator,
    bytes: std.ArrayList(u8) = .empty,
    head: usize = 0,
    fds: std.ArrayList(i32) = .empty,

    pub const deinit = inboxs.deinit;
    pub const feedFds = inboxs.feedFds;
    pub const takeFd = inboxs.takeFd;
    pub const feed = inboxs.feed;
    pub const next = inboxs.next;
};

/// Reads the arguments of a message in order; descriptors come from `inbox`.
pub const Args = struct {
    data: []const u8,
    at: usize = 0,
    inbox: ?*Inbox = null,

    pub const fd = args_of.fd;
    pub const uint = args_of.uint;
    pub const int = args_of.int;
    pub const fixed = args_of.fixed;
    pub const string = args_of.string;
    pub const array = args_of.array;
};
