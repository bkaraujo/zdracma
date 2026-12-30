const std = @import("std");
const testing = std.testing;

const frame = @import("protocol/http2/wire/frame.zig");
const types = @import("protocol/http2/wire/types.zig");
const ErrorCode = types.ErrorCode;
const flags = types.flags;

test "a frame header is written and read back; the reserved bit is dropped" {
    var out = std.Io.Writer.Allocating.init(testing.allocator);
    defer out.deinit();
    try frame.write(&out.writer, .headers, flags.end_headers | flags.end_stream, 5, "abc");
    try testing.expectEqualSlices(u8, &.{ 0, 0, 3, 1, 5, 0, 0, 0, 5, 'a', 'b', 'c' }, out.written());
    var reader = std.Io.Reader.fixed(&.{ 0, 1, 0, 9, 0x4, 0x80, 0, 0, 7 });
    const header = try frame.readHeader(&reader);
    try testing.expectEqual(@as(u24, 256), header.length);
    try testing.expectEqual(types.FrameType.continuation, header.kind);
    try testing.expect(header.has(flags.end_headers));
    try testing.expect(!header.has(flags.end_stream));
    try testing.expectEqual(@as(u31, 7), header.stream);
}

test "the control frames carry their fields" {
    var out = std.Io.Writer.Allocating.init(testing.allocator);
    defer out.deinit();
    try frame.writeSettings(&out.writer, &.{.{ .id = .max_concurrent_streams, .value = 100 }});
    try frame.writeWindowUpdate(&out.writer, 3, 1000);
    try frame.writeReset(&out.writer, 3, .cancel);
    try frame.writeGoaway(&out.writer, 9, .protocol_error);
    try testing.expectEqualSlices(u8, &.{
        0, 0, 6, 4, 0, 0, 0, 0, 0, 0, 3, 0, 0,    0, 100,
        0, 0, 4, 8, 0, 0, 0, 0, 3, 0, 0, 3, 0xe8, 0, 0,
        4, 3, 0, 0, 0, 0, 3, 0, 0, 0, 8, 0, 0,    8, 7,
        0, 0, 0, 0, 0, 0, 0, 0, 9, 0, 0, 0, 1,
    }, out.written());
}

fn setting(id: u16, value: u32) [6]u8 {
    var bytes: [6]u8 = undefined;
    std.mem.writeInt(u16, bytes[0..2], id, .big);
    std.mem.writeInt(u32, bytes[2..6], value, .big);
    return bytes;
}

test "settings are applied, unknown ones ignored" {
    var settings: types.Settings = .{};
    try settings.apply(&(setting(1, 0) ++ setting(2, 0) ++ setting(3, 10) ++ setting(4, 1 << 20) ++ setting(5, 1 << 15) ++
        setting(6, 8192) ++ setting(0x99, 1)));
    try testing.expectEqual(@as(u32, 0), settings.header_table_size);
    try testing.expect(!settings.enable_push);
    try testing.expectEqual(@as(u32, 10), settings.max_concurrent_streams);
    try testing.expectEqual(@as(u32, 1 << 20), settings.initial_window_size);
    try testing.expectEqual(@as(u32, 1 << 15), settings.max_frame_size);
    try testing.expectEqual(@as(u32, 8192), settings.max_header_list_size);
    try settings.apply(&setting(2, 1));
    try testing.expect(settings.enable_push);
}

test "a bad setting is the connection error RFC 9113 names" {
    var settings: types.Settings = .{};
    try testing.expectError(error.FrameSizeError, settings.apply("12345"));
    try testing.expectError(error.ProtocolError, settings.apply(&setting(2, 2)));
    try testing.expectError(error.FlowControlError, settings.apply(&setting(4, 1 << 31)));
    try testing.expectError(error.ProtocolError, settings.apply(&setting(5, 100)));
    try testing.expectError(error.ProtocolError, settings.apply(&setting(5, 1 << 24)));
}

test "each connection error has its code" {
    try testing.expectEqual(ErrorCode.protocol_error, frame.codeOf(error.ProtocolError));
    try testing.expectEqual(ErrorCode.flow_control_error, frame.codeOf(error.FlowControlError));
    try testing.expectEqual(ErrorCode.frame_size_error, frame.codeOf(error.FrameSizeError));
    try testing.expectEqual(ErrorCode.compression_error, frame.codeOf(error.CompressionError));
    try testing.expectEqual(ErrorCode.stream_closed, frame.codeOf(error.StreamClosed));
    try testing.expectEqual(ErrorCode.enhance_your_calm, frame.codeOf(error.EnhanceYourCalm));
}
