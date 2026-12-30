//! The functions of `Portable`, the transport over a stream of `std.Io`, where fibers do not run.
const std = @import("std");
const net = std.Io.net;

const types = @import("persistence/provider/postgresql/types.zig");

// coverage: off
pub fn open(io: std.Io, options: types.Options) !types.Portable {
    return .{ .stream = try connect(io, options.host, options.port) };
}

/// `std.Io` streams have no timeout yet.
pub fn patience(_: *types.Portable, _: u32) void {}

// coverage: off
pub fn attach(self: *types.Portable, io: std.Io, read_buffer: []u8, write_buffer: []u8) void {
    self.reader = self.stream.reader(io, read_buffer);
    self.writer = self.stream.writer(io, write_buffer);
}

// coverage: off
pub fn close(self: *types.Portable, io: std.Io) void {
    self.stream.close(io);
}

// coverage: off
fn connect(io: std.Io, host: []const u8, port: u16) !net.Stream {
    const name = if (std.mem.eql(u8, host, "localhost")) "127.0.0.1" else host;
    if (net.IpAddress.parse(name, port)) |address| {
        return address.connect(io, .{ .mode = .stream });
    } else |_| {
        const host_name = try net.HostName.init(name);
        return host_name.connect(io, port, .{ .mode = .stream });
    }
}
