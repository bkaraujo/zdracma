//! Whether the system prefers a dark theme, asked once of the desktop's portal (`org.freedesktop.appearance`,
//! `color-scheme`) on the session's bus, with `platform/linux/dbus.zig`. Null when there is no answer in time: no bus,
//! no portal, no setting.
// coverage: off
const std = @import("std");
const linux = std.os.linux;

const dbus = @import("infrastructure/ui/platform/linux/dbus.zig");
const system = @import("infrastructure/ui/platform/linux/system.zig");

/// How long the portal has to answer, in milliseconds.
const patience = 500;

/// `address`: `DBUS_SESSION_BUS_ADDRESS`; else the bus is `$XDG_RUNTIME_DIR/bus`.
pub fn prefersDark(address: ?[]const u8, runtime_dir: ?[]const u8) ?bool {
    return ask(address, runtime_dir) catch null;
}

fn ask(address: ?[]const u8, runtime_dir: ?[]const u8) !?bool {
    const path = if (address) |found| dbus.socketPath(found) else null;
    const connection = if (path) |found| try system.Connection.open("", found) else try system.Connection.open(runtime_dir orelse return null, "bus");
    defer connection.close();
    const deadline = system.now() + patience;
    var buffer: [4096]u8 = undefined;
    try connection.send(try dbus.auth(&buffer, linux.getuid()), &.{});
    const answer = try receive(connection, &buffer, 0, deadline) orelse return null;
    if (!dbus.accepted(buffer[0..answer])) return null;
    var out: [1024]u8 = undefined;
    var length = dbus.begin.len;
    @memcpy(out[0..length], dbus.begin);
    length += (try dbus.methodCall(out[length..], dbus.hello)).len;
    length += (try dbus.methodCall(out[length..], dbus.read_scheme)).len;
    try connection.send(out[0..length], &.{});
    return answerOf(connection, &buffer, deadline);
}

/// The messages that come, until the portal's answer.
fn answerOf(connection: system.Connection, buffer: []u8, deadline: i64) !?bool {
    var held: usize = 0;
    while (true) {
        while (try dbus.read(buffer[0..held])) |message| {
            if (dbus.dark(message)) |found| return found;
            std.mem.copyForwards(u8, buffer, buffer[message.size..held]);
            held -= message.size;
        }
        if (held == buffer.len) return null;
        held += try receive(connection, buffer, held, deadline) orelse return null;
    }
}

/// Bytes read into `buffer` after `held`; null when none came before `deadline`.
fn receive(connection: system.Connection, buffer: []u8, held: usize, deadline: i64) !?usize {
    const left = deadline - system.now();
    if (left <= 0) return null;
    const ready = try connection.wait(-1, @intCast(left));
    if (!ready.socket) return null;
    var fds: [system.max_fds]i32 = undefined;
    const got = try connection.receive(buffer[held..], &fds);
    for (got.fds) |fd| _ = linux.close(fd);
    return got.bytes;
}
