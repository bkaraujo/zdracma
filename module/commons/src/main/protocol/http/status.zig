//! Status codes of the responses this layer produces, with their reason phrases.

const std = @import("std");

/// Non-exhaustive: any code in 100..599 can be carried with `Status.custom`.
pub const Status = enum(u16) {
    ok = 200,
    created = 201,
    accepted = 202,
    no_content = 204,
    moved_permanently = 301,
    found = 302,
    see_other = 303,
    not_modified = 304,
    bad_request = 400,
    unauthorized = 401,
    forbidden = 403,
    not_found = 404,
    method_not_allowed = 405,
    request_timeout = 408,
    conflict = 409,
    length_required = 411,
    payload_too_large = 413,
    unsupported_media_type = 415,
    unprocessable_content = 422,
    locked = 423,
    too_many_requests = 429,
    header_fields_too_large = 431,
    internal_server_error = 500,
    not_implemented = 501,
    bad_gateway = 502,
    service_unavailable = 503,
    _,

    /// A status outside the named ones; null when `code` is not in 100..599.
    pub fn custom(number: u16) ?Status {
        if (number < 100 or number > 599) return null;
        return @enumFromInt(number);
    }

    pub fn code(self: Status) u16 {
        return @intFromEnum(self);
    }

    /// The reason phrase, or an empty string for a custom code.
    pub fn reason(self: Status) []const u8 {
        for (reasons) |row| {
            if (row.status == self) return row.text;
        }
        return "";
    }

    /// 1xx, 204 and 304 carry no body.
    pub fn hasBody(self: Status) bool {
        const value = self.code();
        return value >= 200 and value != 204 and value != 304;
    }
};

/// A named status and its reason phrase.
const Row = struct { status: Status, text: []const u8 };

/// The phrase of each named status; a custom code has none.
const reasons = [_]Row{
    .{ .status = .ok, .text = "OK" },
    .{ .status = .created, .text = "Created" },
    .{ .status = .accepted, .text = "Accepted" },
    .{ .status = .no_content, .text = "No Content" },
    .{ .status = .moved_permanently, .text = "Moved Permanently" },
    .{ .status = .found, .text = "Found" },
    .{ .status = .see_other, .text = "See Other" },
    .{ .status = .not_modified, .text = "Not Modified" },
    .{ .status = .bad_request, .text = "Bad Request" },
    .{ .status = .unauthorized, .text = "Unauthorized" },
    .{ .status = .forbidden, .text = "Forbidden" },
    .{ .status = .not_found, .text = "Not Found" },
    .{ .status = .method_not_allowed, .text = "Method Not Allowed" },
    .{ .status = .request_timeout, .text = "Request Timeout" },
    .{ .status = .conflict, .text = "Conflict" },
    .{ .status = .length_required, .text = "Length Required" },
    .{ .status = .payload_too_large, .text = "Content Too Large" },
    .{ .status = .unsupported_media_type, .text = "Unsupported Media Type" },
    .{ .status = .unprocessable_content, .text = "Unprocessable Content" },
    .{ .status = .locked, .text = "Locked" },
    .{ .status = .too_many_requests, .text = "Too Many Requests" },
    .{ .status = .header_fields_too_large, .text = "Request Header Fields Too Large" },
    .{ .status = .internal_server_error, .text = "Internal Server Error" },
    .{ .status = .not_implemented, .text = "Not Implemented" },
    .{ .status = .bad_gateway, .text = "Bad Gateway" },
    .{ .status = .service_unavailable, .text = "Service Unavailable" },
};
