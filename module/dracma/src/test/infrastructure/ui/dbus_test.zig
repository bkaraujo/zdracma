//! The little of D-Bus the client speaks to read the system's color scheme: the opening, the calls, the replies.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const strings = std.testing.expectEqualStrings;
const failure = std.testing.expectError;

const dbus = @import("infrastructure/ui/platform/linux/dbus.zig");

test "the opening names the user by the hexadecimal of its id's digits, and fits its room" {
    var into: [64]u8 = undefined;
    try strings("\x00AUTH EXTERNAL 31303030\r\n", try dbus.auth(&into, 1000));
    try failure(error.Overflow, dbus.auth(into[0..20], 1000));
    try expect(dbus.accepted("OK 1234deadbeef\r\n"));
    try expect(!dbus.accepted("REJECTED EXTERNAL\r\n"));
}

test "a method call reads back: its signature and its strings; with no arguments, no body" {
    var into: [512]u8 = undefined;
    const call = try dbus.methodCall(&into, dbus.read_scheme);
    const message = (try dbus.read(call)) orelse return error.Incomplete;
    try equal(@as(u8, 1), message.kind);
    try strings("ss", message.signature);
    try equal(call.len, message.size);
    try equal(@as(u32, "org.freedesktop.appearance".len), std.mem.readInt(u32, message.body[0..4], .little));
    try equal(@as(?dbus.Message, null), try dbus.read(call[0 .. call.len - 1]));
    try equal(@as(?dbus.Message, null), try dbus.read(call[0..15]));
    const hello = (try dbus.read(try dbus.methodCall(&into, dbus.hello))) orelse return error.Incomplete;
    try strings("", hello.signature);
    try equal(@as(usize, 0), hello.body.len);
}

test "a call that does not fit, or has too many arguments, is an overflow" {
    var into: [512]u8 = undefined;
    try failure(error.Overflow, dbus.methodCall(into[0..3], dbus.hello));
    try failure(error.Overflow, dbus.methodCall(into[0..80], dbus.read_scheme));
    var many: dbus.Call = dbus.read_scheme;
    const xs: [17][]const u8 = @splat("x");
    many.arguments = &xs;
    try failure(error.Overflow, dbus.methodCall(&into, many));
}

/// A reply of `kind` to the serial `reply_to`, with a body of `signature`.
fn reply(into: []u8, kind: u8, reply_to: u32, signature: []const u8, body: []const u8) []const u8 {
    @memset(into, 0);
    var at: usize = 16;
    into[at..][0..4].* = .{ 5, 1, 'u', 0 };
    std.mem.writeInt(u32, into[at + 4 ..][0..4], reply_to, .little);
    at += 8;
    into[at..][0..4].* = .{ 8, 1, 'g', 0 };
    into[at + 4] = @intCast(signature.len);
    @memcpy(into[at + 5 ..][0..signature.len], signature);
    at += 5 + signature.len + 1;
    const fields = at - 16;
    const start = std.mem.alignForward(usize, at, 8);
    @memcpy(into[start..][0..body.len], body);
    into[0..4].* = .{ 'l', kind, 0, 1 };
    std.mem.writeInt(u32, into[4..8], @intCast(body.len), .little);
    std.mem.writeInt(u32, into[8..12], 7, .little);
    std.mem.writeInt(u32, into[12..16], @intCast(fields), .little);
    return into[0 .. start + body.len];
}

/// A variant that holds the `u` `value`.
fn variant(value: u32) [8]u8 {
    return .{ 1, 'u', 0, 0 } ++ std.mem.toBytes(std.mem.nativeToLittle(u32, value));
}

test "the portal's answer: 1 is dark; 0, an error or another body is not; another serial is not the answer" {
    var into: [128]u8 = undefined;
    try equal(@as(?bool, true), dbus.dark((try dbus.read(reply(&into, 2, 2, "v", &variant(1)))).?));
    try equal(@as(?bool, false), dbus.dark((try dbus.read(reply(&into, 2, 2, "v", &variant(0)))).?));
    try equal(@as(?bool, false), dbus.dark((try dbus.read(reply(&into, 3, 2, "s", "\x00\x00\x00\x00\x00"))).?));
    try equal(@as(?bool, false), dbus.dark((try dbus.read(reply(&into, 2, 2, "u", &.{ 1, 0, 0, 0 }))).?));
    try equal(@as(?bool, false), dbus.dark((try dbus.read(reply(&into, 2, 2, "v", &.{ 1, 's', 0, 0, 0, 0, 0, 0 }))).?));
    try equal(@as(?bool, null), dbus.dark((try dbus.read(reply(&into, 2, 1, "v", &variant(1)))).?));
}

/// A message whose header's fields are `fields` and whose body is empty.
fn header(into: []u8, fields: []const u8) []const u8 {
    @memset(into, 0);
    into[0..4].* = .{ 'l', 2, 0, 1 };
    std.mem.writeInt(u32, into[12..16], @intCast(fields.len), .little);
    @memcpy(into[16..][0..fields.len], fields);
    return into[0..std.mem.alignForward(usize, 16 + fields.len, 8)];
}

test "a header cut short, of an unknown type or not little endian is invalid" {
    var into: [64]u8 = undefined;
    try failure(error.Invalid, dbus.read(header(&into, &.{5})));
    try failure(error.Invalid, dbus.read(header(&into, &.{ 5, 1, 'u', 0 })));
    try failure(error.Invalid, dbus.read(header(&into, &.{ 1, 5 })));
    try failure(error.Invalid, dbus.read(header(&into, &.{ 1, 2, 'a', 's', 0 })));
    try failure(error.Invalid, dbus.read(header(&into, &.{ 1, 1, 'b', 0 })));
    var big = into;
    big[0] = 'B';
    try failure(error.Invalid, dbus.read(&big));
}

test "the bus's socket: the path of its unix entry; none for an abstract socket or another transport" {
    try strings("/run/user/1000/bus", dbus.socketPath("tcp:host=x;unix:guid=1,path=/run/user/1000/bus").?);
    try equal(@as(?[]const u8, null), dbus.socketPath("unix:abstract=/tmp/dbus-x"));
    try equal(@as(?[]const u8, null), dbus.socketPath("tcp:host=localhost,port=1"));
}
