const std = @import("std");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

const wire = @import("protobuf/wire.zig");

fn varint(value: u64) ![]const u8 {
    const State = struct {
        var buffer: [16]u8 = undefined;
    };
    var w: std.Io.Writer = .fixed(&State.buffer);
    try wire.writeVarint(&w, value);
    return w.buffered();
}

test "varints of the protobuf documentation" {
    try std.testing.expectEqualSlices(u8, &.{0x01}, try varint(1));
    try std.testing.expectEqualSlices(u8, &.{ 0x96, 0x01 }, try varint(150));
    try std.testing.expectEqualSlices(u8, &.{ 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x01 }, try varint(std.math.maxInt(u64)));
    for ([_]u64{ 0, 1, 127, 128, 150, 16383, 16384, 1 << 35, std.math.maxInt(u64) }) |value| {
        const bytes = try varint(value);
        try expectEqual(bytes.len, wire.varintSize(value));
        var reader: wire.Reader = .{ .rest = bytes };
        try expectEqual(value, try reader.varint());
        try expect(reader.done());
    }
}

test "zigzag of the protobuf documentation" {
    const cases = [_]struct { i64, u64 }{ .{ 0, 0 }, .{ -1, 1 }, .{ 1, 2 }, .{ -2, 3 }, .{ 0x7fffffff, 0xfffffffe }, .{ -0x80000000, 0xffffffff } };
    for (cases) |case| {
        try expectEqual(case[1], wire.zigzag64(case[0]));
        try expectEqual(case[0], wire.unzigzag64(case[1]));
        try expectEqual(@as(u32, @intCast(case[1])), wire.zigzag32(@intCast(case[0])));
        try expectEqual(@as(i32, @intCast(case[0])), wire.unzigzag32(@intCast(case[1])));
    }
    try expectEqual(std.math.maxInt(u64), wire.zigzag64(std.math.minInt(i64)));
    try expectEqual(std.math.minInt(i64), wire.unzigzag64(std.math.maxInt(u64)));
}

test "a varint cut, too long or past 64 bits fails" {
    var cut: wire.Reader = .{ .rest = &.{ 0x96, 0x81 } };
    try expectError(error.Truncated, cut.varint());
    var empty: wire.Reader = .{ .rest = &.{} };
    try expectError(error.Truncated, empty.varint());
    var long: wire.Reader = .{ .rest = &(@as([10]u8, @splat(0x80)) ++ [_]u8{0x00}) };
    try expectError(error.Malformed, long.varint());
    var wide: wire.Reader = .{ .rest = &(@as([9]u8, @splat(0xff)) ++ [_]u8{0x02}) };
    try expectError(error.Malformed, wide.varint());
}

test "a varint may be padded" {
    var padded: wire.Reader = .{ .rest = &.{ 0x81, 0x80, 0x00 } };
    try expectEqual(1, try padded.varint());
}

test "tags" {
    var buffer: [8]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    try wire.writeTag(&w, 1, .varint);
    try wire.writeTag(&w, 2, .len);
    try wire.writeTag(&w, wire.max_number, .i32);
    try std.testing.expectEqualSlices(u8, &.{ 0x08, 0x12, 0xfd, 0xff, 0xff, 0xff, 0x0f }, w.buffered());
    try expectEqual(5, wire.tagSize(wire.max_number));

    var reader: wire.Reader = .{ .rest = w.buffered() };
    try expectEqual(wire.Tag{ .number = 1, .wire = .varint }, try reader.tag());
    try expectEqual(wire.Tag{ .number = 2, .wire = .len }, try reader.tag());
    try expectEqual(wire.Tag{ .number = wire.max_number, .wire = .i32 }, try reader.tag());
}

test "a tag with number 0, past 29 bits, a group or an unknown wire type fails" {
    for ([_][]const u8{ &.{0x00}, &.{0x02}, &.{ 0x80, 0x80, 0x80, 0x80, 0x10 }, &.{0x0b}, &.{0x0c}, &.{0x0e}, &.{0x0f} }) |bytes| {
        var reader: wire.Reader = .{ .rest = bytes };
        try expectError(error.Malformed, reader.tag());
    }
    var cut: wire.Reader = .{ .rest = &.{0x80} };
    try expectError(error.Truncated, cut.tag());
}

test "fixed values and bytes" {
    var reader: wire.Reader = .{ .rest = &.{ 0x01, 0x00, 0x00, 0x80, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03, 'a', 'b', 'c' } };
    try expectEqual(0x80000001, try reader.fixed(u32));
    try expectEqual(2, try reader.fixed(u64));
    try std.testing.expectEqualStrings("abc", try reader.bytes());
    try expect(reader.done());
    try expectError(error.Truncated, reader.fixed(u32));

    var long: wire.Reader = .{ .rest = &.{ 0x04, 'a', 'b', 'c' } };
    try expectError(error.Truncated, long.bytes());
    var cut: wire.Reader = .{ .rest = &.{0x84} };
    try expectError(error.Truncated, cut.bytes());
}

test "skip passes over every wire type" {
    var reader: wire.Reader = .{ .rest = &.{ 0x96, 0x01, 1, 2, 3, 4, 5, 6, 7, 8, 0x02, 'h', 'i', 1, 2, 3, 4 } };
    try reader.skip(.varint);
    try reader.skip(.i64);
    try reader.skip(.len);
    try reader.skip(.i32);
    try expect(reader.done());
    try expectError(error.Truncated, reader.skip(.i32));
}
