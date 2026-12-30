//! The types of the reading of HTTP/1.1, that the client and the server share. The functions are in `lines.zig`; a type
//! names the ones that are its methods.
const lines = @import("protocol/http/wire/lines.zig");

/// The most a message may take; the client bounds the replies it reads with the same limits.
pub const Limits = struct {
    /// Request line plus fields, in bytes.
    max_head: usize = 16 * 1024,
    max_fields: usize = 100,
    max_body: usize = 1024 * 1024,
    /// The limit of the body of the routes that need another than `max_body`, by the method and the path as they came
    /// (escapes not decoded); null for those that don't.
    body_of: *const fn (method: []const u8, path: []const u8) ?usize = lines.sameBody,

    pub const bodyOf = lines.bodyOf;
};

/// Why a message could not be read; `statusOf` of `server/parser.zig` says which ones the server answers, and with what.
pub const ParseError = error{
    /// The peer closed before a full request: nothing to answer.
    ConnectionClosed,
    ReadFailed,
    BadRequest,
    MethodNotAllowed,
    HeadTooLarge,
    BodyTooLarge,
    OutOfMemory,
};
