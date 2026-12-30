//! The functions of `RequestLogger`, the filter that says in the log, at `debug`, each URL asked of the server (the page,
//! its files and the API) and how long its answer took, so the line comes once it is ready, or failed. It comes first in
//! the chain, so what the other filters refuse shows too. The URL is written encoded again, so what comes from outside
//! cannot break the line, and what was typed in a search (the parameter `search`: names, descriptions) is left out.
const std = @import("std");

const http = @import("protocol/http.zig");
const types = @import("web/filter/request_logger/types.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.web.filter.request_logger";

/// Ready for the chain of the server; with nothing kept, it has no context.
pub fn filter(_: types.RequestLogger) http.Filter {
    return .{ .call = run };
}

fn run(_: ?*anyopaque, arena: std.mem.Allocator, request: *http.Request, next: http.Next) anyerror!http.Response {
    const watch: @import("time.zig").clock.Stopwatch = .start();
    defer watch.debug(module_name, "{f}", .{types.LoggedUrl{ .request = request }});
    return next.run(arena, request);
}

pub fn format(self: types.LoggedUrl, out: *std.Io.Writer) std.Io.Writer.Error!void {
    for (@tagName(self.request.method)) |letter| try out.writeByte(std.ascii.toUpper(letter));
    try out.writeByte(' ');

    const encode = std.Uri.Component.percentEncode;
    try encode(out, self.request.path, plain);
    for (self.request.query, 0..) |param, index| {
        try out.writeByte(if (index == 0) '?' else '&');
        try encode(out, param.name, plain);
        try out.writeByte('=');
        const typed = std.mem.eql(u8, param.name, "search") and param.value.len > 0;
        if (typed) try out.writeAll("***") else try encode(out, param.value, plain);
    }
}

/// What goes in the line as it is; the rest, as `%XX`.
fn plain(char: u8) bool {
    return std.ascii.isAlphanumeric(char) or std.mem.findScalar(u8, "/-._~,:@", char) != null;
}
