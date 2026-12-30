//! HPACK (RFC 7541), the header compression of HTTP/2. The decoder keeps the dynamic table that the peer's encoder fills
//! (`table.zig`).
//! The encoder keeps none: a field that the static table has whole goes as its index, any other as a literal that no
//! table keeps (with the name's index when the static table has the name), so the peer holds no state of ours. Each
//! string goes in Huffman when that is shorter.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;

const huffman = @import("protocol/http2/hpack/huffman.zig");
const types = @import("protocol/http2/hpack/types.zig");
const Cursor = types.Cursor;
const Decoder = types.Decoder;
const Error = types.DecodeError;
const Field = types.Field;

/// RFC 7541, Appendix A; index 1 is the first.
const static_table = [_]Field{
    .{ .name = ":authority", .value = "" },
    .{ .name = ":method", .value = "GET" },
    .{ .name = ":method", .value = "POST" },
    .{ .name = ":path", .value = "/" },
    .{ .name = ":path", .value = "/index.html" },
    .{ .name = ":scheme", .value = "http" },
    .{ .name = ":scheme", .value = "https" },
    .{ .name = ":status", .value = "200" },
    .{ .name = ":status", .value = "204" },
    .{ .name = ":status", .value = "206" },
    .{ .name = ":status", .value = "304" },
    .{ .name = ":status", .value = "400" },
    .{ .name = ":status", .value = "404" },
    .{ .name = ":status", .value = "500" },
    .{ .name = "accept-charset", .value = "" },
    .{ .name = "accept-encoding", .value = "gzip, deflate" },
    .{ .name = "accept-language", .value = "" },
    .{ .name = "accept-ranges", .value = "" },
    .{ .name = "accept", .value = "" },
    .{ .name = "access-control-allow-origin", .value = "" },
    .{ .name = "age", .value = "" },
    .{ .name = "allow", .value = "" },
    .{ .name = "authorization", .value = "" },
    .{ .name = "cache-control", .value = "" },
    .{ .name = "content-disposition", .value = "" },
    .{ .name = "content-encoding", .value = "" },
    .{ .name = "content-language", .value = "" },
    .{ .name = "content-length", .value = "" },
    .{ .name = "content-location", .value = "" },
    .{ .name = "content-range", .value = "" },
    .{ .name = "content-type", .value = "" },
    .{ .name = "cookie", .value = "" },
    .{ .name = "date", .value = "" },
    .{ .name = "etag", .value = "" },
    .{ .name = "expect", .value = "" },
    .{ .name = "expires", .value = "" },
    .{ .name = "from", .value = "" },
    .{ .name = "host", .value = "" },
    .{ .name = "if-match", .value = "" },
    .{ .name = "if-modified-since", .value = "" },
    .{ .name = "if-none-match", .value = "" },
    .{ .name = "if-range", .value = "" },
    .{ .name = "if-unmodified-since", .value = "" },
    .{ .name = "last-modified", .value = "" },
    .{ .name = "link", .value = "" },
    .{ .name = "location", .value = "" },
    .{ .name = "max-forwards", .value = "" },
    .{ .name = "proxy-authenticate", .value = "" },
    .{ .name = "proxy-authorization", .value = "" },
    .{ .name = "range", .value = "" },
    .{ .name = "referer", .value = "" },
    .{ .name = "refresh", .value = "" },
    .{ .name = "retry-after", .value = "" },
    .{ .name = "server", .value = "" },
    .{ .name = "set-cookie", .value = "" },
    .{ .name = "strict-transport-security", .value = "" },
    .{ .name = "transfer-encoding", .value = "" },
    .{ .name = "user-agent", .value = "" },
    .{ .name = "vary", .value = "" },
    .{ .name = "via", .value = "" },
    .{ .name = "www-authenticate", .value = "" },
};

/// Largest integer read: beyond it the block is refused.
const integer_max: u64 = std.math.maxInt(u32);

/// The size an entry counts in the table: name, value and 32 (RFC 7541, 4.1).
pub fn entrySize(field: Field) usize {
    return field.name.len + field.value.len + 32;
}

/// `limit` is the table size this side announced (`SETTINGS_HEADER_TABLE_SIZE`).
pub fn init(gpa: Allocator, limit: usize) Decoder {
    return .{ .table = .init(gpa, limit) };
}

pub fn deinit(self: *Decoder) void {
    self.table.deinit();
}

/// The fields of a whole header block, in order, copied to `arena`, up to `max` bytes by `entrySize`: one byte of
/// the block may stand for a whole entry of the table. A block that fails may have changed the table: the connection
/// cannot go on.
pub fn decode(self: *Decoder, arena: Allocator, block: []const u8, max: usize) Error![]const Field {
    var cursor: Cursor = .{ .bytes = block };
    var fields: std.ArrayList(Field) = .empty;
    var left = max;
    while (cursor.at < block.len) {
        const first = block[cursor.at];
        if (first & 0x80 != 0) {
            const field = try lookup(self, try readInteger(&cursor, 7));
            try spend(&left, field);
            try fields.append(arena, .{ .name = try arena.dupe(u8, field.name), .value = try arena.dupe(u8, field.value) });
        } else if (first & 0xc0 == 0x40) {
            const field = try literal(self, arena, &cursor, 6, true);
            try spend(&left, field);
            try fields.append(arena, field);
        } else if (first & 0xe0 == 0x20) {
            if (fields.items.len > 0) return error.CompressionFailed;
            try self.table.resize(try readInteger(&cursor, 5));
        } else {
            const field = try literal(self, arena, &cursor, 4, false);
            try spend(&left, field);
            try fields.append(arena, field);
        }
    }
    return fields.items;
}

fn spend(left: *usize, field: Field) Error!void {
    const size = entrySize(field);
    if (size > left.*) return error.TooLarge;
    left.* -= size;
}

/// A literal field; `indexed` adds it to the table.
fn literal(self: *Decoder, arena: Allocator, cursor: *Cursor, prefix: u3, indexed: bool) Error!Field {
    const index = try readInteger(cursor, prefix);
    const name = if (index == 0) try readString(cursor, arena) else try arena.dupe(u8, (try lookup(self, index)).name);
    const field: Field = .{ .name = name, .value = try readString(cursor, arena) };
    if (indexed) try self.table.add(field);
    return field;
}

fn lookup(self: *const Decoder, index: usize) Error!Field {
    if (index == 0) return error.CompressionFailed;
    if (index <= static_table.len) return static_table[index - 1];
    return self.table.get(index - static_table.len - 1) orelse error.CompressionFailed;
}

fn readByte(self: *Cursor) Error!u8 {
    if (self.at >= self.bytes.len) return error.CompressionFailed;
    defer self.at += 1;
    return self.bytes[self.at];
}

/// An integer whose first byte keeps `prefix` bits (RFC 7541, 5.1).
fn readInteger(self: *Cursor, prefix: u3) Error!usize {
    const mask: u8 = (@as(u8, 1) << prefix) - 1;
    var value: u64 = (try readByte(self)) & mask;
    if (value < mask) return @intCast(value);
    var shift: u6 = 0;
    while (true) {
        if (shift > 28) return error.CompressionFailed;
        const next = try readByte(self);
        value += @as(u64, next & 0x7f) << shift;
        if (value > integer_max) return error.CompressionFailed;
        if (next & 0x80 == 0) return @intCast(value);
        shift += 7;
    }
}

/// A string (RFC 7541, 5.2), copied to `arena`.
fn readString(self: *Cursor, arena: Allocator) Error![]const u8 {
    if (self.at >= self.bytes.len) return error.CompressionFailed;
    const coded = self.bytes[self.at] & 0x80 != 0;
    const length = try readInteger(self, 7);
    if (length > self.bytes.len - self.at) return error.CompressionFailed;
    const raw = self.bytes[self.at..][0..length];
    self.at += length;
    if (!coded) return arena.dupe(u8, raw);
    var out = std.Io.Writer.Allocating.init(arena);
    huffman.decode(&out.writer, raw) catch |err| return switch (err) {
        error.InvalidHuffman => error.CompressionFailed,
        error.WriteFailed => error.OutOfMemory,
    };
    return out.written();
}

fn plan(field: Field) types.Plan {
    var named: usize = 0;
    for (static_table, 1..) |entry, index| {
        if (!std.mem.eql(u8, entry.name, field.name)) continue;
        if (std.mem.eql(u8, entry.value, field.value)) return .{ .index = index, .whole = true };
        if (named == 0) named = index;
    }
    return .{ .index = named, .whole = false };
}

/// Writes `fields` as one header block, with no state kept on either side.
pub fn encode(w: *Writer, fields: []const Field) Writer.Error!void {
    for (fields) |field| {
        const how = plan(field);
        if (how.whole) {
            try writeInteger(w, 7, 0x80, how.index);
            continue;
        }
        try writeInteger(w, 4, 0x00, how.index);
        if (how.index == 0) try writeString(w, field.name);
        try writeString(w, field.value);
    }
}

/// `fields` as one block, in `arena`. `shrunk`: the peer asked for a table smaller than the default, so the first
/// block after it opens with a size update, to 0, since no field of ours goes there; without it the peer refuses it.
// unwraps: 2
pub fn encodeBlock(self: *types.Encoder, arena: Allocator, fields: []const Field, shrunk: bool) Allocator.Error![]const u8 {
    const drop = shrunk and !self.dropped;
    const bytes = try arena.alloc(u8, encodedLength(fields) + @intFromBool(drop));
    var into = Writer.fixed(bytes);
    // Sized for both: they fit.
    if (drop) writeInteger(&into, 5, 0x20, 0) catch unreachable;
    encode(&into, fields) catch unreachable;
    self.dropped = self.dropped or drop;
    return bytes;
}

/// The bytes `encode` writes for `fields`.
pub fn encodedLength(fields: []const Field) usize {
    var total: usize = 0;
    for (fields) |field| {
        const how = plan(field);
        if (how.whole) {
            total += integerLength(7, how.index);
            continue;
        }
        total += integerLength(4, how.index) + stringLength(field.value);
        if (how.index == 0) total += stringLength(field.name);
    }
    return total;
}

fn integerLength(prefix: u3, value: usize) usize {
    const mask: usize = (@as(usize, 1) << prefix) - 1;
    if (value < mask) return 1;
    var length: usize = 2;
    var rest = value - mask;
    while (rest >= 0x80) : (rest >>= 7) length += 1;
    return length;
}

fn stringLength(text: []const u8) usize {
    const length = @min(huffman.encodedLength(text), text.len);
    return integerLength(7, length) + length;
}

/// `value` in an integer of `prefix` bits, the bits above them taken from `flags`.
pub fn writeInteger(w: *Writer, prefix: u3, flags: u8, value: usize) Writer.Error!void {
    const mask: u8 = (@as(u8, 1) << prefix) - 1;
    if (value < mask) return w.writeByte(flags | @as(u8, @intCast(value)));
    try w.writeByte(flags | mask);
    var rest = value - mask;
    while (rest >= 0x80) {
        try w.writeByte(@as(u8, @truncate(rest)) | 0x80);
        rest >>= 7;
    }
    try w.writeByte(@intCast(rest));
}

fn writeString(w: *Writer, text: []const u8) Writer.Error!void {
    const coded = huffman.encodedLength(text);
    if (coded < text.len) {
        try writeInteger(w, 7, 0x80, coded);
        return huffman.encode(w, text);
    }
    try writeInteger(w, 7, 0x00, text.len);
    try w.writeAll(text);
}
