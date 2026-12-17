const std = @import("std");
const gpa = std.testing.allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const equalStrings = std.testing.expectEqualStrings;

const wire = @import("infrastructure/ui/platform/linux/wire.zig");

test "a request is the header, then the arguments in words" {
    var out: wire.Outbox = .{ .gpa = gpa };
    defer out.deinit();
    try out.send(7, 3, .{ @as(u32, 10), @as(i32, -2), 5 });
    try equal(@as(usize, 20), out.bytes.items.len);
    var inbox: wire.Inbox = .{ .gpa = gpa };
    defer inbox.deinit();
    try inbox.feed(out.bytes.items);
    const message = (try inbox.next()).?;
    try equal(@as(u32, 7), message.object);
    try equal(@as(u16, 3), message.opcode);
    var args: wire.Args = .{ .data = message.body };
    try equal(@as(u32, 10), try args.uint());
    try equal(@as(i32, -2), try args.int());
    try equal(@as(i32, 5), try args.fixed());
    try equal(error.Truncated, args.uint());
    try equal(@as(?wire.Message, null), try inbox.next());
}

test "a string has its length with the NUL, the NUL and the padding to a word" {
    var out: wire.Outbox = .{ .gpa = gpa };
    defer out.deinit();
    try out.send(1, 0, .{@as([]const u8, "abc")});
    try out.send(1, 1, .{@as([]const u8, "abcd")});
    try out.send(1, 2, .{@as([]const u8, "")});
    // 8 + 4 + 4, then 8 + 4 + 8, then 8 + 4 + 4.
    try equal(@as(usize, 16 + 20 + 16), out.bytes.items.len);
    var inbox: wire.Inbox = .{ .gpa = gpa };
    defer inbox.deinit();
    try inbox.feed(out.bytes.items);
    for ([_][]const u8{ "abc", "abcd", "" }) |text| {
        var args: wire.Args = .{ .data = (try inbox.next()).?.body };
        try equalStrings(text, try args.string());
    }
}

test "a descriptor is handed beside the bytes, and not written in them" {
    var out: wire.Outbox = .{ .gpa = gpa };
    defer out.deinit();
    try out.send(4, 0, .{ @as(u32, 9), wire.Fd{ .fd = 33 }, @as(u32, 1) });
    try equal(@as(usize, 16), out.bytes.items.len);
    try equal(@as(i32, 33), out.fds.items[0]);
    out.clear();
    try equal(@as(usize, 0), out.bytes.items.len);
    try equal(@as(usize, 0), out.fds.items.len);
}

test "a request past the size of the field is refused and leaves nothing behind" {
    var out: wire.Outbox = .{ .gpa = gpa };
    defer out.deinit();
    try out.send(1, 0, .{@as(u32, 1)});
    const long = try gpa.alloc(u8, wire.max_message);
    defer gpa.free(long);
    @memset(long, 'x');
    try equal(error.TooLong, out.send(1, 1, .{@as([]const u8, long)}));
    try equal(@as(usize, 12), out.bytes.items.len);
}

test "messages come whole, even when they arrive in pieces or together" {
    var out: wire.Outbox = .{ .gpa = gpa };
    defer out.deinit();
    try out.send(1, 0, .{@as(u32, 100)});
    try out.send(2, 5, .{@as(u32, 200)});
    var inbox: wire.Inbox = .{ .gpa = gpa };
    defer inbox.deinit();
    try inbox.feed(out.bytes.items[0..6]);
    try equal(@as(?wire.Message, null), try inbox.next());
    try inbox.feed(out.bytes.items[6..11]);
    try equal(@as(?wire.Message, null), try inbox.next());
    try inbox.feed(out.bytes.items[11..]);
    try equal(@as(u32, 1), (try inbox.next()).?.object);
    try equal(@as(u16, 5), (try inbox.next()).?.opcode);
    try equal(@as(?wire.Message, null), try inbox.next());
}

test "a size that cannot be a message ends the connection" {
    var inbox: wire.Inbox = .{ .gpa = gpa };
    defer inbox.deinit();
    try inbox.feed(&.{ 1, 0, 0, 0, 0, 0, 4, 0 });
    try equal(error.Malformed, inbox.next());
    var odd: wire.Inbox = .{ .gpa = gpa };
    defer odd.deinit();
    try odd.feed(&.{ 1, 0, 0, 0, 0, 0, 10, 0 });
    try equal(error.Malformed, odd.next());
}

test "arguments that are not there or not well formed are errors" {
    var empty: wire.Args = .{ .data = &.{} };
    try equal(error.Truncated, empty.int());
    try equal(error.MissingFd, empty.fd());
    var no_nul: wire.Args = .{ .data = &.{ 2, 0, 0, 0, 'a', 'b', 0, 0 } };
    try equal(error.Malformed, no_nul.string());
    var none: wire.Args = .{ .data = &.{ 0, 0, 0, 0 } };
    try equal(error.Malformed, none.string());
    var short: wire.Args = .{ .data = &.{ 9, 0, 0, 0, 1, 2, 3, 4 } };
    try equal(error.Truncated, short.array());
    var array: wire.Args = .{ .data = &.{ 3, 0, 0, 0, 1, 2, 3, 0, 7, 0, 0, 0 } };
    try expect(std.mem.eql(u8, &.{ 1, 2, 3 }, try array.array()));
    try equal(@as(u32, 7), try array.uint());
}
