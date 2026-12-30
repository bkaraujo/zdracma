//! The frames of HTTP/2 (RFC 9113, 4 and 6): the 9-byte header, the types, flags, error codes and settings.
const std = @import("std");
const Reader = std.Io.Reader;
const Writer = std.Io.Writer;

/// What a client sends first on a connection of HTTP/2 (RFC 9113, 3.4), before its SETTINGS.
pub const preface = "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n";

/// Bytes before the payload of a frame: length (3), type, flags and stream (4).
pub const header_size = 9;

/// The smallest SETTINGS_MAX_FRAME_SIZE, and the size every frame may have before the settings say more.
pub const min_frame_size = 16_384;
/// The largest SETTINGS_MAX_FRAME_SIZE a side may announce: the length of a frame has 24 bits.
pub const max_frame_size = (1 << 24) - 1;
/// The largest a flow-control window may grow; past it is a flow-control error.
pub const max_window: i64 = std.math.maxInt(u31);
/// The bytes a flow-control window starts with, of the connection or of a stream, before the settings say another.
pub const default_window = 65_535;

/// What a frame is, by the byte of its header; one not named here is carried as it came.
pub const Type = enum(u8) {
    data = 0,
    headers = 1,
    priority = 2,
    rst_stream = 3,
    settings = 4,
    push_promise = 5,
    ping = 6,
    goaway = 7,
    window_update = 8,
    continuation = 9,
    _,
};

/// The bits of `Header.flags`. The same bit means one thing or another by the type of the frame.
pub const flags = struct {
    /// DATA and HEADERS.
    pub const end_stream: u8 = 0x1;
    /// SETTINGS and PING.
    pub const ack: u8 = 0x1;
    pub const end_headers: u8 = 0x4;
    pub const padded: u8 = 0x8;
    pub const priority: u8 = 0x20;
};

/// Why a stream was reset (RST_STREAM) or the connection ended (GOAWAY).
pub const ErrorCode = enum(u32) {
    no_error = 0x0,
    protocol_error = 0x1,
    internal_error = 0x2,
    flow_control_error = 0x3,
    settings_timeout = 0x4,
    stream_closed = 0x5,
    frame_size_error = 0x6,
    refused_stream = 0x7,
    cancel = 0x8,
    compression_error = 0x9,
    connect_error = 0xa,
    enhance_your_calm = 0xb,
    inadequate_security = 0xc,
    http_1_1_required = 0xd,
    _,
};

/// A connection error (RFC 9113, 5.4.1), by the code that GOAWAY carries.
pub const ConnectionError = error{ ProtocolError, FlowControlError, FrameSizeError, CompressionError, StreamClosed, EnhanceYourCalm };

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

/// The 9 bytes before each payload. `length` is of the payload alone; stream 0 is the connection itself.
pub const Header = struct {
    length: u24,
    kind: Type,
    flags: u8 = 0,
    /// The reserved bit is dropped on reading and written as zero.
    stream: u31 = 0,

    pub fn has(self: Header, flag: u8) bool {
        return self.flags & flag != 0;
    }
};

pub fn readHeader(r: *Reader) Reader.Error!Header {
    const bytes = try r.takeArray(header_size);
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
pub fn write(w: *Writer, kind: Type, frame_flags: u8, stream: u31, payload: []const u8) Writer.Error!void {
    try writeHeader(w, .{ .length = @intCast(payload.len), .kind = kind, .flags = frame_flags, .stream = stream });
    try w.writeAll(payload);
}

/// The payload without its padding (RFC 9113, 6.1).
pub fn unpad(header: Header, payload: []const u8) ConnectionError![]const u8 {
    if (!header.has(flags.padded)) return payload;
    if (payload.len == 0 or payload[0] >= payload.len) return error.ProtocolError;
    return payload[1 .. payload.len - payload[0]];
}

pub fn writeSettings(w: *Writer, values: []const Setting) Writer.Error!void {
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

/// The settings `Settings` keeps, by their number on the wire; any other is ignored.
pub const SettingId = enum(u16) {
    header_table_size = 0x1,
    enable_push = 0x2,
    max_concurrent_streams = 0x3,
    initial_window_size = 0x4,
    max_frame_size = 0x5,
    max_header_list_size = 0x6,
    _,
};

/// One entry of a SETTINGS frame: 6 bytes on the wire.
pub const Setting = struct { id: SettingId, value: u32 };

/// The HPACK table both sides begin with.
pub const default_table_size = 4096;

/// The settings of one side, as its SETTINGS frames left them.
pub const Settings = struct {
    header_table_size: u32 = default_table_size,
    /// It asked at least once for an HPACK table below the default: the encoder has to say it obeys (RFC 7541, 4.2).
    table_shrunk: bool = false,
    enable_push: bool = true,
    max_concurrent_streams: u32 = std.math.maxInt(u32),
    initial_window_size: u32 = default_window,
    max_frame_size: u32 = min_frame_size,
    max_header_list_size: u32 = std.math.maxInt(u32),

    /// Applies the payload of a SETTINGS frame; an unknown setting is ignored. The error code is that of the
    /// connection error that a bad value is (RFC 9113, 6.5.2).
    pub fn apply(self: *Settings, payload: []const u8) ConnectionError!void {
        if (payload.len % 6 != 0) return error.FrameSizeError;
        var at: usize = 0;
        while (at < payload.len) : (at += 6) {
            const id: SettingId = @fromBackingInt(@intCast(std.mem.readInt(u16, payload[at..][0..2], .big)));
            try self.set(id, std.mem.readInt(u32, payload[at + 2 ..][0..4], .big));
        }
    }

    fn set(self: *Settings, id: SettingId, value: u32) ConnectionError!void {
        switch (id) {
            .header_table_size => {
                self.header_table_size = value;
                self.table_shrunk = self.table_shrunk or value < default_table_size;
            },
            .enable_push => {
                if (value > 1) return error.ProtocolError;
                self.enable_push = value == 1;
            },
            .max_concurrent_streams => self.max_concurrent_streams = value,
            .initial_window_size => {
                if (value > max_window) return error.FlowControlError;
                self.initial_window_size = value;
            },
            .max_frame_size => {
                if (value < min_frame_size or value > max_frame_size) return error.ProtocolError;
                self.max_frame_size = value;
            },
            .max_header_list_size => self.max_header_list_size = value,
            _ => {},
        }
    }
};
