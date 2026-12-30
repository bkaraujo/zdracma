//! The frames of HTTP/2 (RFC 9113, 4 and 6): reading and writing the 9-byte header, the control frames and the settings.
const std = @import("std");
const Reader = std.Io.Reader;
const Writer = std.Io.Writer;

const types = @import("protocol/http2/wire/types.zig");
const ConnectionError = types.ConnectionError;
const ErrorCode = types.ErrorCode;
const Header = types.Header;
const Settings = types.Settings;

/// The code GOAWAY carries for `err`.
pub fn codeOf(err: ConnectionError) ErrorCode {
    return switch (err) {
        error.ProtocolError => .protocol_error,
        error.FlowControlError => .flow_control_error,
        error.FrameSizeError => .frame_size_error,
        error.CompressionError => .compression_error,
        error.StreamClosed => .stream_closed,
        error.EnhanceYourCalm => .enhance_your_calm,
    };
}

pub fn has(self: Header, flag: u8) bool {
    return self.flags & flag != 0;
}

pub fn readHeader(r: *Reader) Reader.Error!Header {
    const bytes = try r.takeArray(types.header_size);
    return .{
        .length = std.mem.readInt(u24, bytes[0..3], .big),
        .kind = @fromBackingInt(@intCast(bytes[3])),
        .flags = bytes[4],
        .stream = @truncate(std.mem.readInt(u32, bytes[5..9], .big)),
    };
}

pub fn writeHeader(w: *Writer, header: Header) Writer.Error!void {
    try w.writeInt(u24, header.length, .big);
    try w.writeByte(@backingInt(header.kind));
    try w.writeByte(header.flags);
    try w.writeInt(u32, header.stream, .big);
}

/// A whole frame: its header and `payload`.
pub fn write(w: *Writer, kind: types.FrameType, frame_flags: u8, stream: u31, payload: []const u8) Writer.Error!void {
    try writeHeader(w, .{ .length = @intCast(payload.len), .kind = kind, .flags = frame_flags, .stream = stream });
    try w.writeAll(payload);
}

/// The payload without its padding (RFC 9113, 6.1).
pub fn unpad(header: Header, payload: []const u8) ConnectionError![]const u8 {
    if (!header.has(types.flags.padded)) return payload;
    if (payload.len == 0 or payload[0] >= payload.len) return error.ProtocolError;
    return payload[1 .. payload.len - payload[0]];
}

pub fn writeSettings(w: *Writer, values: []const types.Setting) Writer.Error!void {
    try writeHeader(w, .{ .length = @intCast(values.len * 6), .kind = .settings });
    for (values) |setting| {
        try w.writeInt(u16, @backingInt(setting.id), .big);
        try w.writeInt(u32, setting.value, .big);
    }
}

pub fn writeWindowUpdate(w: *Writer, stream: u31, increment: u31) Writer.Error!void {
    try writeHeader(w, .{ .length = 4, .kind = .window_update, .stream = stream });
    try w.writeInt(u32, increment, .big);
}

pub fn writeReset(w: *Writer, stream: u31, code: ErrorCode) Writer.Error!void {
    try writeHeader(w, .{ .length = 4, .kind = .rst_stream, .stream = stream });
    try w.writeInt(u32, @backingInt(code), .big);
}

pub fn writeGoaway(w: *Writer, last_stream: u31, code: ErrorCode) Writer.Error!void {
    try writeHeader(w, .{ .length = 8, .kind = .goaway });
    try w.writeInt(u32, last_stream, .big);
    try w.writeInt(u32, @backingInt(code), .big);
}

/// Applies the payload of a SETTINGS frame; an unknown setting is ignored. The error code is that of the
/// connection error that a bad value is (RFC 9113, 6.5.2).
pub fn apply(self: *Settings, payload: []const u8) ConnectionError!void {
    if (payload.len % 6 != 0) return error.FrameSizeError;
    var at: usize = 0;
    while (at < payload.len) : (at += 6) {
        const id: types.SettingId = @fromBackingInt(@intCast(std.mem.readInt(u16, payload[at..][0..2], .big)));
        try set(self, id, std.mem.readInt(u32, payload[at + 2 ..][0..4], .big));
    }
}

fn set(self: *Settings, id: types.SettingId, value: u32) ConnectionError!void {
    switch (id) {
        .header_table_size => {
            self.header_table_size = value;
            self.table_shrunk = self.table_shrunk or value < types.default_table_size;
        },
        .enable_push => {
            if (value > 1) return error.ProtocolError;
            self.enable_push = value == 1;
        },
        .max_concurrent_streams => self.max_concurrent_streams = value,
        .initial_window_size => {
            if (value > types.max_window) return error.FlowControlError;
            self.initial_window_size = value;
        },
        .max_frame_size => {
            if (value < types.min_frame_size or value > types.max_frame_size) return error.ProtocolError;
            self.max_frame_size = value;
        },
        .max_header_list_size => self.max_header_list_size = value,
        _ => {},
    }
}
