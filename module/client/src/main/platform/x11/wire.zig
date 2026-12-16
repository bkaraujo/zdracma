//! The X11 wire format, with no socket: requests are written to an `Outbox`, bytes read from the socket go to an
//! `Inbox` that cuts them into messages. Everything is in this machine's byte order, which the client says it speaks in
//! the setup. A request is its opcode, a byte, its length in 4-byte words and its fields, padded to a word; the server
//! counts the requests (the sequence number its replies, errors and events carry). What it sends is the setup's
//! answer first, then 32-byte events and errors, and replies of 32 bytes and more.
const std = @import("std");
const Allocator = std.mem.Allocator;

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

/// The requests waiting to be sent, the descriptors that go with them, and the number of the last one.
pub const Outbox = struct {
    gpa: Allocator,
    bytes: std.ArrayList(u8) = .empty,
    fds: std.ArrayList(i32) = .empty,
    /// The sequence number of the last request (the setup is not one).
    sequence: u16 = 0,
    start: usize = 0,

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
};

/// The bytes received that no message has used yet.
pub const Inbox = struct {
    gpa: Allocator,
    bytes: std.ArrayList(u8) = .empty,
    head: usize = 0,
    /// The setup's answer has come: from then on messages are events, errors and replies.
    setup_done: bool = false,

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
        const size = self.sizeOf(pending) orelse return null;
        if (pending.len < size) return null;
        self.head += size;
        self.setup_done = true;
        return pending[0..size];
    }

    /// Null when not even the part that says the size has come.
    fn sizeOf(self: *const Inbox, pending: []const u8) ?usize {
        if (!self.setup_done) {
            if (pending.len < 8) return null;
            return 8 + @as(usize, read16(pending, 6)) * 4;
        }
        if (pending.len < 32) return null;
        const kind = pending[0] & 0x7f;
        if (kind != 1 and kind != 35) return 32;
        return 32 + @as(usize, read32(pending, 4)) * 4;
    }
};
