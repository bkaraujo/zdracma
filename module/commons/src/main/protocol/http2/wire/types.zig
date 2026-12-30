//! The types of the frames of HTTP/2, that the client and the server share, with the constants of the protocol. The
//! functions are in `frame.zig`; a type names the ones that are its methods.
const std = @import("std");

const frames = @import("protocol/http2/wire/frame.zig");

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
/// The HPACK table both sides begin with.
pub const default_table_size = 4096;

/// What a frame is, by the byte of its header; one not named here is carried as it came.
pub const FrameType = enum(u8) {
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

/// The 9 bytes before each payload. `length` is of the payload alone; stream 0 is the connection itself.
pub const Header = struct {
    length: u24,
    kind: FrameType,
    flags: u8 = 0,
    /// The reserved bit is dropped on reading and written as zero.
    stream: u31 = 0,

    pub const has = frames.has;
};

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

    pub const apply = frames.apply;
};
