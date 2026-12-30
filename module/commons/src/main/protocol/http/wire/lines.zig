//! Reads the parts of a message of HTTP/1.1 from a `std.Io.Reader`, for the client and the server: lines, fields and body
//! (fixed length or chunked). The reader's buffer bounds the longest line; `Limits` bound the rest.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Reader = std.Io.Reader;

const digits_mod = @import("protocol/http/message/digits.zig");
const http = @import("protocol/http/message/types.zig");
const types = @import("protocol/http/wire/types.zig");
const Error = types.ParseError;
const Limits = types.Limits;

/// The limit of the body of a request to `target`, its query included.
pub fn bodyOf(self: *const Limits, method: []const u8, target: []const u8) usize {
    const mark = std.mem.findScalar(u8, target, '?') orelse target.len;
    return self.body_of(method, target[0..mark]) orelse self.max_body;
}

/// The default of `Limits.body_of`: every route takes `max_body`.
pub fn sameBody(_: []const u8, _: []const u8) ?usize {
    return null;
}

/// A line without its CRLF, in the reader's buffer: the next read may overwrite it. A line that ends in LF alone, or
/// has a CR before its end, is refused: a proxy in front that takes either otherwise would see another request
/// (smuggling).
pub fn readLine(reader: *Reader, budget: *usize) Error![]const u8 {
    const raw = reader.takeDelimiterInclusive('\n') catch |err| return mapRead(err);
    if (raw.len > budget.*) return error.HeadTooLarge;
    budget.* -= raw.len;
    if (raw.len < 2 or raw[raw.len - 2] != '\r') return error.BadRequest;
    const line = raw[0 .. raw.len - 2];
    if (std.mem.findScalar(u8, line, '\r') != null) return error.BadRequest;
    return line;
}

pub fn mapRead(err: Reader.DelimiterError) Error {
    return switch (err) {
        error.EndOfStream => error.ConnectionClosed,
        error.ReadFailed => error.ReadFailed,
        error.StreamTooLong => error.HeadTooLarge,
    };
}

pub fn mapHeader(err: http.HeaderError) Error {
    return switch (err) {
        error.InvalidHeader => error.BadRequest,
        error.OutOfMemory => error.OutOfMemory,
    };
}

pub fn readFields(arena: Allocator, reader: *Reader, limits: Limits, budget: *usize, headers: *http.Headers) Error!void {
    while (true) {
        const line = try readLine(reader, budget);
        if (line.len == 0) return;
        if (headers.count() >= limits.max_fields) return error.HeadTooLarge;
        const colon = std.mem.findScalar(u8, line, ':') orelse return error.BadRequest;
        const value = std.mem.trim(u8, line[colon + 1 ..], " \t");
        headers.add(arena, line[0..colon], value) catch |err| return mapHeader(err);
    }
}

pub fn readBody(arena: Allocator, reader: *Reader, headers: *const http.Headers, max: usize) Error![]const u8 {
    const encoding = try headers.only("transfer-encoding");
    const length = try headers.only("content-length");
    if (encoding != null and length != null) return error.BadRequest;
    if (encoding) |value| {
        if (!std.ascii.eqlIgnoreCase(std.mem.trim(u8, value, " \t"), "chunked")) return error.BadRequest;
        return readChunked(arena, reader, max);
    }
    const size = try digits_mod.number(length orelse return "", 10);
    if (size > max) return error.BodyTooLarge;
    var body: std.ArrayList(u8) = .empty;
    try readInto(arena, reader, &body, size);
    return body.items;
}

/// What a body takes before any byte of it arrives.
const first_piece = 64 * 1024;

/// Reads `size` bytes more of the body. Memory follows what arrived, not what the client says it will send: each piece
/// is at most as long as all that came before it.
fn readInto(arena: Allocator, reader: *Reader, body: *std.ArrayList(u8), size: usize) Error!void {
    var left = size;
    while (left > 0) {
        const piece = @min(left, @max(first_piece, body.items.len));
        reader.readSliceAll(try body.addManyAsSlice(arena, piece)) catch |err| return mapBody(err);
        left -= piece;
    }
}

pub fn mapBody(err: Reader.Error) Error {
    return switch (err) {
        error.EndOfStream => error.BadRequest,
        error.ReadFailed => error.ReadFailed,
    };
}

/// The most the extensions of the chunks and the trailers may have together.
const max_extra = 16 * 1024;
/// The digits of a size; zeros before them are extra.
const max_digits = 16;

/// Refuses a quoted string left open at the end of the line, and controls other than a tab: a proxy in front that
/// takes the CRLF inside the quotes as part of the string would end the chunk elsewhere (smuggling).
fn checkExtensions(text: []const u8) Error!void {
    var quoted = false;
    var escaped = false;
    for (text) |char| {
        if (std.ascii.isControl(char) and char != '\t') return error.BadRequest;
        if (escaped) {
            escaped = false;
        } else if (quoted and char == '\\') {
            escaped = true;
        } else if (char == '"') {
            quoted = !quoted;
        }
    }
    if (quoted) return error.BadRequest;
}

/// The sizes of the chunks count in what `max` allows of the body: `max_extra` is for the rest.
fn readChunked(arena: Allocator, reader: *Reader, max: usize) Error![]const u8 {
    var body: std.ArrayList(u8) = .empty;
    var budget: usize = max_extra;
    while (true) {
        var whole: usize = std.math.maxInt(usize);
        const line = try readLine(reader, &whole);
        const semicolon = std.mem.findScalar(u8, line, ';') orelse line.len;
        const digits = std.mem.trim(u8, line[0..semicolon], " \t");
        const size = try digits_mod.number(digits, 16);
        try checkExtensions(line[semicolon..]);
        const extra = line.len - @min(digits.len, max_digits);
        if (extra > budget) return error.HeadTooLarge;
        budget -= extra;
        if (size == 0) break;
        if (size > max - body.items.len) return error.BodyTooLarge;
        try readInto(arena, reader, &body, size);
        if ((try readLine(reader, &whole)).len != 0) return error.BadRequest;
    }
    while ((try readLine(reader, &budget)).len != 0) {}
    return body.items;
}
