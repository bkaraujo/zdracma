//! Status codes of the responses this layer produces, with their reason phrases.

const types = @import("protocol/http/message/types.zig");
const Status = types.Status;

/// A status outside the named ones; null when `number` is not in 100..599.
pub fn custom(number: u16) ?Status {
    if (number < 100 or number > 599) return null;
    return @fromBackingInt(@intCast(number));
}

pub fn code(self: Status) u16 {
    return @backingInt(self);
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

/// The phrase of each named status; a custom code has none.
const reasons = [_]types.Reason{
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
