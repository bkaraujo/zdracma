//! Writes a response to a `std.Io.Writer`: status line, fields, then the body (sized or chunked).

const std = @import("std");

const message = @import("protocol/http/message.zig");

/// `keep_alive` picks the `Connection` field; `head_only` answers a HEAD (fields, no body).
pub fn writeResponse(w: *std.Io.Writer, response: *const message.Response, keep_alive: bool, head_only: bool) !void {
    const status = response.status;
    try w.print("HTTP/1.1 {d} {s}\r\n", .{ status.code(), status.reason() });
    for (response.headers.entries.items) |field| try w.print("{s}: {s}\r\n", .{ field.name, field.value });
    try w.writeAll(if (keep_alive) "connection: keep-alive\r\n" else "connection: close\r\n");
    try writeBody(w, response, head_only);
    try w.flush();
}

fn writeBody(w: *std.Io.Writer, response: *const message.Response, head_only: bool) !void {
    switch (response.body) {
        .bytes => |bytes| {
            const sent = response.status.hasBody();
            if (sent) try w.print("content-length: {d}\r\n", .{bytes.len});
            try w.writeAll("\r\n");
            if (sent and !head_only) try w.writeAll(bytes);
        },
        .stream => |stream| {
            try w.writeAll("transfer-encoding: chunked\r\n\r\n");
            if (!head_only) try writeStream(w, stream.write, stream.context);
        },
    }
}

fn writeStream(w: *std.Io.Writer, write: message.StreamFn, context: ?*anyopaque) !void {
    try w.flush();
    try write(context, .{ .out = w });
    try w.writeAll("0\r\n\r\n");
}
