//! The messages of HTTP, that the client and the server share: requests and responses, with their fields and cookies.
//!
//! This file is their public interface, which `protocol/http.zig` gives again with the two sides; the files of `message/`
//! are private.
const std = @import("std");

const types = @import("protocol/http/message/types.zig");
pub const Body = types.Body;
pub const Chunked = types.Chunked;
pub const Cookie = types.Cookie;
pub const Entry = types.Entry;
pub const HeaderError = types.HeaderError;
pub const Headers = types.Headers;
pub const MediaType = types.MediaType;
pub const Method = types.Method;
pub const Param = types.Param;
pub const Request = types.Request;
pub const Response = types.Response;
pub const SameSite = types.SameSite;
pub const Status = types.Status;
pub const StreamFn = types.StreamFn;
pub const TargetError = types.TargetError;

/// Puts in `request` the path and the query of `target`, decoded, as the server does with the target of a request line.
pub fn splitTarget(arena: std.mem.Allocator, target: []const u8, request: *Request) TargetError!void {
    const targets = @import("protocol/http/message/target.zig");

    return targets.splitTarget(arena, target, request);
}
