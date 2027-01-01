//! The types of `platform/x11/wire`. The functions are in the other files of the directory; a type names the ones that
//! are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const inbox = @import("infrastructure/ui/platform/x11/wire/inbox.zig");
const wire = @import("infrastructure/ui/platform/x11/wire/wire.zig");

/// The requests waiting to be sent, the descriptors that go with them, and the number of the last one.
pub const Outbox = struct {
    gpa: Allocator,
    bytes: std.ArrayList(u8) = .empty,
    fds: std.ArrayList(i32) = .empty,
    /// The sequence number of the last request (the setup is not one).
    sequence: u16 = 0,
    start: usize = 0,

    pub const deinit = wire.deinit;
    pub const clear = wire.clear;
    pub const begin = wire.begin;
    pub const card8 = wire.card8;
    pub const card16 = wire.card16;
    pub const card32 = wire.card32;
    pub const data = wire.data;
    pub const end = wire.end;
    pub const fd = wire.fd;
};

/// The bytes received that no message has used yet.
pub const Inbox = struct {
    gpa: Allocator,
    bytes: std.ArrayList(u8) = .empty,
    head: usize = 0,
    /// The setup's answer has come: from then on messages are events, errors and replies.
    setup_done: bool = false,

    pub const deinit = inbox.deinit;
    pub const feed = inbox.feed;
    pub const next = inbox.next;
};
