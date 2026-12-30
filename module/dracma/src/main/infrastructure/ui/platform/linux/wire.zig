//! The Wayland wire format, with no socket: requests are written to an `Outbox`, bytes read from the socket go to an
//! `Inbox` that cuts them into messages. A message is a header (object id, then size and opcode in one word, native
//! endian) and its arguments in 4-byte words; file descriptors travel beside the bytes, not in them, and are taken in
//! the order of the messages that carry them.
const std = @import("std");
const Allocator = std.mem.Allocator;

/// Bytes before the arguments of a message: the object id, then the size and the opcode.
pub const header_size = 8;
/// The size field has 16 bits.
pub const max_message = std.math.maxInt(u16);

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
        try self.word(object);
        try self.word(opcode);
        const info = @typeInfo(@TypeOf(args)).@"struct";
        inline for (info.field_names, info.field_types) |name, kind| {
            const value = @field(args, name);
            switch (kind) {
                i32 => try self.word(@bitCast(value)),
                []const u8 => try self.string(value),
                Fd => try self.fds.append(self.gpa, value.fd),
                Array => try self.array(value.bytes),
                else => try self.word(value),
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
        try self.word(@intCast(bytes.len));
        try self.bytes.appendSlice(self.gpa, bytes);
        try self.bytes.appendNTimes(self.gpa, 0, padding(bytes.len));
    }

    /// Length with the closing NUL, the text, the NUL and zeros up to a word.
    fn string(self: *Outbox, text: []const u8) Allocator.Error!void {
        try self.word(@intCast(text.len + 1));
        try self.bytes.appendSlice(self.gpa, text);
        try self.bytes.appendNTimes(self.gpa, 0, padding(text.len + 1) + 1);
    }
};

const native = @import("builtin").cpu.arch.endian();

/// Zeros after `len` bytes to reach a whole word.
fn padding(len: usize) usize {
    return (4 - len % 4) % 4;
}

/// One message read: its arguments are valid until the next `feed`.
pub const Message = struct { object: u32, opcode: u16, body: []const u8 };

/// The bytes received that no message has used yet, and the descriptors that came with them.
pub const Inbox = struct {
    gpa: Allocator,
    bytes: std.ArrayList(u8) = .empty,
    head: usize = 0,
    fds: std.ArrayList(i32) = .empty,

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
};

/// Reads the arguments of a message in order; descriptors come from `inbox`.
pub const Args = struct {
    data: []const u8,
    at: usize = 0,
    inbox: ?*Inbox = null,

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
        const total = @as(usize, len) + padding(len);
        if (self.data.len - self.at < total) return error.Truncated;
        defer self.at += total;
        return self.data[self.at..][0..len];
    }
};
