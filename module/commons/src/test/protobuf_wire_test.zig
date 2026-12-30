const std = @import("std");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

const types = @import("protobuf/types.zig");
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
        var reader: types.Reader = .{ .rest = bytes };
        try expectEqual(value, try wire.readVarint(&reader));
        try expect(wire.done(reader));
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
    var cut: types.Reader = .{ .rest = &.{ 0x96, 0x81 } };
    try expectError(error.Truncated, wire.readVarint(&cut));
    var empty: types.Reader = .{ .rest = &.{} };
    try expectError(error.Truncated, wire.readVarint(&empty));
    var long: types.Reader = .{ .rest = &(@as([10]u8, @splat(0x80)) ++ [_]u8{0x00}) };
    try expectError(error.Malformed, wire.readVarint(&long));
    var wide: types.Reader = .{ .rest = &(@as([9]u8, @splat(0xff)) ++ [_]u8{0x02}) };
    try expectError(error.Malformed, wire.readVarint(&wide));
}

test "a varint may be padded" {
    var padded: types.Reader = .{ .rest = &.{ 0x81, 0x80, 0x00 } };
    try expectEqual(1, try wire.readVarint(&padded));
}

test "tags" {
    var buffer: [8]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    try wire.writeTag(&w, 1, .varint);
    try wire.writeTag(&w, 2, .len);
    try wire.writeTag(&w, types.max_number, .i32);
    try std.testing.expectEqualSlices(u8, &.{ 0x08, 0x12, 0xfd, 0xff, 0xff, 0xff, 0x0f }, w.buffered());
    try expectEqual(5, wire.tagSize(types.max_number));

    var reader: types.Reader = .{ .rest = w.buffered() };
    try expectEqual(types.Tag{ .number = 1, .wire = .varint }, try wire.readTag(&reader));
    try expectEqual(types.Tag{ .number = 2, .wire = .len }, try wire.readTag(&reader));
    try expectEqual(types.Tag{ .number = types.max_number, .wire = .i32 }, try wire.readTag(&reader));
}

test "a tag with number 0, past 29 bits, a group or an unknown wire type fails" {
    for ([_][]const u8{ &.{0x00}, &.{0x02}, &.{ 0x80, 0x80, 0x80, 0x80, 0x10 }, &.{0x0b}, &.{0x0c}, &.{0x0e}, &.{0x0f} }) |bytes| {
        var reader: types.Reader = .{ .rest = bytes };
        try expectError(error.Malformed, wire.readTag(&reader));
    }
    var cut: types.Reader = .{ .rest = &.{0x80} };
    try expectError(error.Truncated, wire.readTag(&cut));
}

test "fixed values and bytes" {
    var reader: types.Reader = .{ .rest = &.{ 0x01, 0x00, 0x00, 0x80, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03, 'a', 'b', 'c' } };
    try expectEqual(0x80000001, try wire.readFixed(&reader, u32));
    try expectEqual(2, try wire.readFixed(&reader, u64));
    try std.testing.expectEqualStrings("abc", try wire.readBytes(&reader));
    try expect(wire.done(reader));
    try expectError(error.Truncated, wire.readFixed(&reader, u32));

    var long: types.Reader = .{ .rest = &.{ 0x04, 'a', 'b', 'c' } };
    try expectError(error.Truncated, wire.readBytes(&long));
    var cut: types.Reader = .{ .rest = &.{0x84} };
    try expectError(error.Truncated, wire.readBytes(&cut));
}

test "skip passes over every wire type" {
    var reader: types.Reader = .{ .rest = &.{ 0x96, 0x01, 1, 2, 3, 4, 5, 6, 7, 8, 0x02, 'h', 'i', 1, 2, 3, 4 } };
    try wire.skip(&reader, .varint);
    try wire.skip(&reader, .i64);
    try wire.skip(&reader, .len);
    try wire.skip(&reader, .i32);
    try expect(wire.done(reader));
    try expectError(error.Truncated, wire.skip(&reader, .i32));
}
