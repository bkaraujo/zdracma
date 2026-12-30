//! The messages of the protocol: how one is framed on the way out, and how the ones of the server are read.
const std = @import("std");

const driver = @import("persistence/driver/types.zig");
const types = @import("persistence/provider/postgresql/types.zig");

/// Tag and length of a message whose body has `size` bytes.
pub fn header(w: *std.Io.Writer, tag: u8, size: usize) !void {
    try w.writeByte(tag);
    try w.writeInt(u32, @intCast(size + 4), .big);
}

pub fn bind(w: *std.Io.Writer, params: []const driver.Param) !void {
    var size: usize = 1 + 1 + 2 + 2 + 2;
    for (params) |param| size += 4 + if (param) |value| value.len else 0;
    try header(w, 'B', size);
    try w.writeAll("\x00\x00");
    try w.writeInt(u16, 0, .big);
    try w.writeInt(u16, @intCast(params.len), .big);
    for (params) |param| {
        const value = param orelse {
            try w.writeInt(i32, -1, .big);
            continue;
        };
        try w.writeInt(i32, @intCast(value.len), .big);
        try w.writeAll(value);
    }
    try w.writeInt(u16, 0, .big);
}

pub fn receive(self: *types.PgConnection) !types.Message {
    const r = &self.transport.reader.interface;
    const head = r.takeArray(5) catch return lost(self);
    const length = std.mem.readInt(u32, head[1..5], .big);
    const tag = head[0];
    if (length < 4 or length - 4 > self.read_buffer.len) {
        self.connection.broken = true;
        return types.Error.Protocol;
    }
    const body = r.take(length - 4) catch return lost(self);
    return .{ .tag = tag, .body = body };
}

/// Reads up to `ReadyForQuery`.
pub fn drain(self: *types.PgConnection) !void {
    while (true) {
        const message = try receive(self);
        if (message.tag == 'Z') return ready(self, message.body);
        if (message.tag == 'E') return refused(self, message.body);
    }
}

/// What a `ReadyForQuery` says of the transaction: `I` idle, `T` in one, `E` in a failed one.
pub fn ready(self: *types.PgConnection, body: []const u8) void {
    if (body.len == 0) return;
    self.connection.transaction = switch (body[0]) {
        'I' => .none,
        'T' => .open,
        else => .failed,
    };
}

/// Keeps the text of an `ErrorResponse`.
pub fn refused(self: *types.PgConnection, body: []const u8) types.Error {
    const port = &self.connection;
    port.code_len = 0;
    var fields = std.mem.splitScalar(u8, body, 0);
    while (fields.next()) |field| {
        if (field.len == 0) continue;
        switch (field[0]) {
            'M' => {
                port.message_len = @min(field.len - 1, port.message_buffer.len);
                @memcpy(port.message_buffer[0..port.message_len], field[1..][0..port.message_len]);
            },
            'C' => {
                port.code_len = @min(field.len - 1, port.code_buffer.len);
                @memcpy(port.code_buffer[0..port.code_len], field[1..][0..port.code_len]);
            },
            else => {},
        }
    }
    return types.Error.Postgres;
}

pub fn lost(self: *types.PgConnection) types.Error {
    self.connection.broken = true;
    return types.Error.ConnectionLost;
}
