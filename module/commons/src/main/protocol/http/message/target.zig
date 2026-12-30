//! The target of a request: its path and its query, decoded.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("protocol/http/message/types.zig");
const Error = types.TargetError;

/// Puts in `request` the path and the query of `target`.
pub fn splitTarget(arena: Allocator, target: []const u8, request: *types.Request) Error!void {
    const mark = std.mem.findScalar(u8, target, '?') orelse target.len;
    const path = try decode(arena, target[0..mark], false);
    request.path = if (path.len > 1) std.mem.trimEnd(u8, path, "/") else path;
    if (request.path.len == 0 or request.path[0] != '/') return error.BadRequest;
    if (mark < target.len) request.query = try parseQuery(arena, target[mark + 1 ..]);
}

pub fn parseQuery(arena: Allocator, text: []const u8) Error![]const types.Param {
    var list: std.ArrayList(types.Param) = .empty;
    var pairs = std.mem.tokenizeScalar(u8, text, '&');
    while (pairs.next()) |pair| {
        const equals = std.mem.findScalar(u8, pair, '=') orelse pair.len;
        const value = if (equals < pair.len) pair[equals + 1 ..] else "";
        try list.append(arena, .{ .name = try decode(arena, pair[0..equals], true), .value = try decode(arena, value, true) });
    }
    return list.items;
}

/// Percent-decoding; `plus` also turns `+` into a space (query and forms, not paths).
pub fn decode(arena: Allocator, text: []const u8, plus: bool) Error![]const u8 {
    const out = try arena.alloc(u8, text.len);
    var length: usize = 0;
    var index: usize = 0;
    while (index < text.len) : (length += 1) {
        if (text[index] == '%') {
            out[length] = try escape(text, index);
            index += 3;
        } else {
            out[length] = if (plus and text[index] == '+') ' ' else text[index];
            index += 1;
        }
    }
    return out[0..length];
}

/// The byte of the `%XX` at `index`.
fn escape(text: []const u8, index: usize) Error!u8 {
    const digits = @import("protocol/http/message/digits.zig");

    if (index + 3 > text.len) return error.BadRequest;
    return @intCast(try digits.number(text[index + 1 .. index + 3], 16));
}
