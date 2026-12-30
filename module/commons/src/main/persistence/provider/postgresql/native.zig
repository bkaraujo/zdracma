//! The functions of `Native`, the transport over a `Socket`.
const std = @import("std");

const types = @import("persistence/provider/postgresql/types.zig");

pub fn open(io: std.Io, options: types.Options) !types.Native {
    const concurrency = @import("concurrency.zig");
    return .{ .socket = try concurrency.Socket.connect(io, options.host, options.port, options.timeouts.connect_ms) };
}

/// The longest wait from now on, in milliseconds; 0 is no limit.
pub fn patience(self: *types.Native, timeout_ms: u32) void {
    self.socket.timeout_ms = timeout_ms;
}

/// Once the transport is where it stays.
pub fn attach(self: *types.Native, _: std.Io, read_buffer: []u8, write_buffer: []u8) void {
    self.reader = self.socket.reader(read_buffer);
    self.writer = self.socket.writer(write_buffer);
}

pub fn close(self: *types.Native, _: std.Io) void {
    self.socket.close();
}
