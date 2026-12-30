//! The little of D-Bus the client speaks, to ask the desktop's portal whether the system prefers dark: the
//! authentication by the user's id, a method call whose arguments are strings, and the reply's serial and body. Little
//! endian only (what the bus answers on the machines the client runs on); nothing here touches a socket.
const std = @import("std");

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

/// The opening of the connection: a NUL, then `AUTH EXTERNAL` with the user's id, in hexadecimal of its digits (the
/// ASCII of a digit `d` is `0x3d`).
pub fn auth(into: []u8, uid: u32) Error![]const u8 {
    const opening = "\x00AUTH EXTERNAL ";
    var digits: [10]u8 = undefined;
    const decimal = digits[0..std.fmt.printInt(&digits, uid, 10, .lower, .{})];
    const size = opening.len + decimal.len * 2 + 2;
    if (into.len < size) return error.Overflow;
    @memcpy(into[0..opening.len], opening);
    for (decimal, 0..) |digit, index| into[opening.len + index * 2 ..][0..2].* = .{ '3', digit };
    @memcpy(into[size - 2 .. size], "\r\n");
    return into[0..size];
}

/// The server's answer to `auth` let it in.
pub fn accepted(answer: []const u8) bool {
    return std.mem.startsWith(u8, answer, "OK ");
}

/// Sent once `accepted`: from here on the connection carries messages.
pub const begin = "BEGIN\r\n";

/// Writes a message into `bytes`, which is the caller's; alignment counts from its start.
const Writer = struct {
    bytes: []u8,
    at: usize = 0,

    fn pad(self: *Writer, alignment: usize) Error!void {
        while (self.at % alignment != 0) try self.byte(0);
    }

    fn byte(self: *Writer, value: u8) Error!void {
        if (self.at >= self.bytes.len) return error.Overflow;
        self.bytes[self.at] = value;
        self.at += 1;
    }

    fn int(self: *Writer, value: u32) Error!void {
        try self.pad(4);
        for (std.mem.toBytes(std.mem.nativeToLittle(u32, value))) |b| try self.byte(b);
    }

    /// `s` and `o`: the length, the bytes and a NUL.
    fn string(self: *Writer, text: []const u8) Error!void {
        try self.int(@intCast(text.len));
        for (text) |b| try self.byte(b);
        try self.byte(0);
    }

    /// `g`: the length in a byte, the bytes and a NUL.
    fn signature(self: *Writer, text: []const u8) Error!void {
        try self.byte(@intCast(text.len));
        for (text) |b| try self.byte(b);
        try self.byte(0);
    }

    /// A field of the header: its code, then a variant of one type.
    fn field(self: *Writer, code: u8, kind: u8, text: []const u8) Error!void {
        try self.pad(8);
        try self.byte(code);
        try self.signature(&[_]u8{kind});
        if (kind == 'g') try self.signature(text) else try self.string(text);
    }

    fn put(self: *Writer, at: usize, value: u32) void {
        std.mem.writeInt(u32, self.bytes[at..][0..4], value, .little);
    }
};

/// The method call `call` in `into`, with no reply asked to be left out.
pub fn methodCall(into: []u8, call: Call) Error![]const u8 {
    var w: Writer = .{ .bytes = into };
    for ([_]u8{ 'l', 1, 0, 1 }) |b| try w.byte(b);
    for (0..3) |_| try w.int(0);
    try w.field(1, 'o', call.path);
    try w.field(2, 's', call.interface);
    try w.field(3, 's', call.member);
    try w.field(6, 's', call.destination);
    var types: [16]u8 = undefined;
    if (call.arguments.len > types.len) return error.Overflow;
    @memset(types[0..call.arguments.len], 's');
    if (call.arguments.len > 0) try w.field(8, 'g', types[0..call.arguments.len]);
    w.put(12, @intCast(w.at - 16));
    try w.pad(8);
    const body = w.at;
    for (call.arguments) |argument| try w.string(argument);
    w.put(4, @intCast(w.at - body));
    w.put(8, call.serial);
    return into[0..w.at];
}

/// A message read: its type (2 a return, 3 an error), the serial it answers (0 for none) and its body.
pub const Message = struct { kind: u8, reply_to: u32, signature: []const u8, body: []const u8, size: usize };

/// Reads a message, or its body, from `bytes`; what it gives as text points into them.
const Reader = struct {
    bytes: []const u8,
    at: usize = 0,

    fn pad(self: *Reader, alignment: usize) void {
        self.at = std.mem.alignForward(usize, self.at, alignment);
    }

    fn byte(self: *Reader) Error!u8 {
        if (self.at >= self.bytes.len) return error.Invalid;
        self.at += 1;
        return self.bytes[self.at - 1];
    }

    fn int(self: *Reader) Error!u32 {
        self.pad(4);
        if (self.at + 4 > self.bytes.len) return error.Invalid;
        self.at += 4;
        return std.mem.readInt(u32, self.bytes[self.at - 4 ..][0..4], .little);
    }

    fn take(self: *Reader, length: usize) Error![]const u8 {
        if (length + 1 > self.bytes.len - @min(self.at, self.bytes.len)) return error.Invalid;
        self.at += length + 1;
        return self.bytes[self.at - length - 1 .. self.at - 1];
    }

    /// A value of `kind` in a field of the header: kept as text, or as its number for `u`.
    fn value(self: *Reader, kind: u8) Error!Value {
        return switch (kind) {
            'u' => .{ .number = try self.int() },
            's', 'o' => .{ .text = try self.take(try self.int()) },
            'g' => .{ .text = try self.take(try self.byte()) },
            else => error.Invalid,
        };
    }
};

/// The value of a field of the header.
const Value = union(enum) { number: u32, text: []const u8 };

/// The first message in `bytes`; null when it has not all come yet.
pub fn read(bytes: []const u8) Error!?Message {
    if (bytes.len < 16) return null;
    if (bytes[0] != 'l') return error.Invalid;
    var r: Reader = .{ .bytes = bytes, .at = 12 };
    const fields = try r.int();
    const body = std.mem.alignForward(usize, 16 + @as(usize, fields), 8);
    const size = body + std.mem.readInt(u32, bytes[4..8], .little);
    if (bytes.len < size) return null;
    r.bytes = bytes[0 .. 16 + fields];
    var message: Message = .{ .kind = bytes[1], .reply_to = 0, .signature = "", .body = bytes[body..size], .size = size };
    while (r.at < r.bytes.len) try field(&r, &message);
    return message;
}

/// A field of the header: the serial answered (5) and the body's signature (8) are kept.
fn field(r: *Reader, message: *Message) Error!void {
    r.pad(8);
    const code = try r.byte();
    const kind = try r.take(try r.byte());
    if (kind.len != 1) return error.Invalid;
    const found = try r.value(kind[0]);
    if (code == 5 and found == .number) message.reply_to = found.number;
    if (code == 8 and found == .text) message.signature = found.text;
}

/// The number in a body of one variant that holds a `u` (what the portal's `ReadOne` returns).
pub fn variantNumber(message: Message) Error!u32 {
    if (!std.mem.eql(u8, message.signature, "v")) return error.Invalid;
    var r: Reader = .{ .bytes = message.body };
    const inner = try r.take(try r.byte());
    if (!std.mem.eql(u8, inner, "u")) return error.Invalid;
    return r.int();
}

/// The path of the socket in the bus's address (`unix:path=…`, entries split by `;`, keys by `,`); null when it has
/// none (an abstract socket, another transport).
pub fn socketPath(address: []const u8) ?[]const u8 {
    var entries = std.mem.splitScalar(u8, address, ';');
    while (entries.next()) |entry| {
        if (!std.mem.startsWith(u8, entry, "unix:")) continue;
        var keys = std.mem.splitScalar(u8, entry["unix:".len..], ',');
        while (keys.next()) |key| {
            if (std.mem.startsWith(u8, key, "path=")) return key["path=".len..];
        }
    }
    return null;
}

/// The portal's call that reads the color scheme the system prefers.
pub const read_scheme: Call = .{
    .serial = 2,
    .destination = "org.freedesktop.portal.Desktop",
    .path = "/org/freedesktop/portal/desktop",
    .interface = "org.freedesktop.portal.Settings",
    .member = "ReadOne",
    .arguments = &.{ "org.freedesktop.appearance", "color-scheme" },
};

/// The first call on a connection, which the bus requires.
pub const hello: Call = .{
    .serial = 1,
    .destination = "org.freedesktop.DBus",
    .path = "/org/freedesktop/DBus",
    .interface = "org.freedesktop.DBus",
    .member = "Hello",
};

/// What the portal's answer to `read_scheme` says: true for dark (1), false for light or no preference; null while
/// `message` is not that answer.
pub fn dark(message: Message) ?bool {
    if (message.reply_to != read_scheme.serial) return null;
    if (message.kind != 2) return false;
    const number = variantNumber(message) catch return false;
    return number == 1;
}
