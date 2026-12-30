//! HPACK (RFC 7541), the header compression of HTTP/2. The decoder keeps the dynamic table that the peer's encoder fills.
//! The encoder keeps none: a field that the static table has whole goes as its index, any other as a literal that no
//! table keeps (with the name's index when the static table has the name), so the peer holds no state of ours. Each
//! string goes in Huffman when that is shorter.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;

const huffman = @import("protocol/http2/huffman.zig");

/// One header field, pseudo-fields included. It only borrows its slices.
pub const Field = struct { name: []const u8, value: []const u8 };

/// Why a header block was not decoded.
pub const Error = error{
    /// A block that does not decode: an index of no entry, an integer too large, a string past the end, bad Huffman,
    /// or a size update above the limit or after a field.
    CompressionFailed,
    /// The fields take more than the limit of `decode`.
    TooLarge,
    OutOfMemory,
};

/// RFC 7541, Appendix A; index 1 is the first.
pub const static_table = [_]Field{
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

/// The entries the peer's encoder added, newest last. Each entry owns one allocation holding its name and its value.
pub const DynamicTable = struct {
    gpa: Allocator,
    entries: std.ArrayList(Field) = .empty,
    /// The sum of `entrySize` of the entries.
    size: usize = 0,
    /// The size the encoder set last, at most `limit`.
    capacity: usize,
    /// The size that the settings allow.
    limit: usize,

    pub fn init(gpa: Allocator, limit: usize) DynamicTable {
        return .{ .gpa = gpa, .capacity = limit, .limit = limit };
    }

    pub fn deinit(self: *DynamicTable) void {
        while (self.entries.items.len > 0) self.evict();
        self.entries.deinit(self.gpa);
    }

    /// The entry `index` counted from the newest, 0 being the newest; null past the oldest.
    pub fn get(self: *const DynamicTable, index: usize) ?Field {
        const items = self.entries.items;
        if (index >= items.len) return null;
        return items[items.len - 1 - index];
    }

    /// Adds `field`, evicting the oldest to make room; one larger than the capacity empties the table and is not kept.
    pub fn add(self: *DynamicTable, field: Field) Allocator.Error!void {
        const needed = entrySize(field);
        while (self.entries.items.len > 0 and self.size + needed > self.capacity) self.evict();
        if (needed > self.capacity) return;
        const owned = try self.gpa.alloc(u8, field.name.len + field.value.len);
        errdefer self.gpa.free(owned);
        @memcpy(owned[0..field.name.len], field.name);
        @memcpy(owned[field.name.len..], field.value);
        try self.entries.append(self.gpa, .{ .name = owned[0..field.name.len], .value = owned[field.name.len..] });
        self.size += needed;
    }

    /// A size update of the encoder: evicts until the entries fit.
    pub fn resize(self: *DynamicTable, capacity: usize) Error!void {
        if (capacity > self.limit) return error.CompressionFailed;
        self.capacity = capacity;
        while (self.size > capacity) self.evict();
    }

    fn evict(self: *DynamicTable) void {
        const oldest = self.entries.orderedRemove(0);
        self.size -= entrySize(oldest);
        self.gpa.free(oldest.name.ptr[0 .. oldest.name.len + oldest.value.len]);
    }
};

/// Reads the header blocks of a connection, all of them and in order: each may change the table the next one needs.
pub const Decoder = struct {
    table: DynamicTable,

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
                const field = try self.lookup(try cursor.integer(7));
                try spend(&left, field);
                try fields.append(arena, .{ .name = try arena.dupe(u8, field.name), .value = try arena.dupe(u8, field.value) });
            } else if (first & 0xc0 == 0x40) {
                const field = try self.literal(arena, &cursor, 6, true);
                try spend(&left, field);
                try fields.append(arena, field);
            } else if (first & 0xe0 == 0x20) {
                if (fields.items.len > 0) return error.CompressionFailed;
                try self.table.resize(try cursor.integer(5));
            } else {
                const field = try self.literal(arena, &cursor, 4, false);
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
        const index = try cursor.integer(prefix);
        const name = if (index == 0) try cursor.string(arena) else try arena.dupe(u8, (try self.lookup(index)).name);
        const field: Field = .{ .name = name, .value = try cursor.string(arena) };
        if (indexed) try self.table.add(field);
        return field;
    }

    fn lookup(self: *const Decoder, index: usize) Error!Field {
        if (index == 0) return error.CompressionFailed;
        if (index <= static_table.len) return static_table[index - 1];
        return self.table.get(index - static_table.len - 1) orelse error.CompressionFailed;
    }
};

/// Reads a header block.
const Cursor = struct {
    bytes: []const u8,
    at: usize = 0,

    fn byte(self: *Cursor) Error!u8 {
        if (self.at >= self.bytes.len) return error.CompressionFailed;
        defer self.at += 1;
        return self.bytes[self.at];
    }

    /// An integer whose first byte keeps `prefix` bits (RFC 7541, 5.1).
    fn integer(self: *Cursor, prefix: u3) Error!usize {
        const mask: u8 = (@as(u8, 1) << prefix) - 1;
        var value: u64 = (try self.byte()) & mask;
        if (value < mask) return @intCast(value);
        var shift: u6 = 0;
        while (true) {
            if (shift > 28) return error.CompressionFailed;
            const next = try self.byte();
            value += @as(u64, next & 0x7f) << shift;
            if (value > integer_max) return error.CompressionFailed;
            if (next & 0x80 == 0) return @intCast(value);
            shift += 7;
        }
    }

    /// A string (RFC 7541, 5.2), copied to `arena`.
    fn string(self: *Cursor, arena: Allocator) Error![]const u8 {
        if (self.at >= self.bytes.len) return error.CompressionFailed;
        const coded = self.bytes[self.at] & 0x80 != 0;
        const length = try self.integer(7);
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
};

/// How `encode` writes a field: the index of the static table with its name (0 without), and whether the value is that
/// entry's too.
const Plan = struct { index: usize, whole: bool };

fn plan(field: Field) Plan {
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

/// Makes the header blocks of a connection.
pub const Encoder = struct {
    /// The peer was told that its table holds nothing of ours.
    dropped: bool = false,

    /// `fields` as one block, in `arena`. `shrunk`: the peer asked for a table smaller than the default, so the first
    /// block after it opens with a size update, to 0, since no field of ours goes there; without it the peer refuses it.
    // unwraps: 2
    pub fn block(self: *Encoder, arena: Allocator, fields: []const Field, shrunk: bool) Allocator.Error![]const u8 {
        const drop = shrunk and !self.dropped;
        const bytes = try arena.alloc(u8, encodedLength(fields) + @intFromBool(drop));
        var into = Writer.fixed(bytes);
        // Sized for both: they fit.
        if (drop) writeInteger(&into, 5, 0x20, 0) catch unreachable;
        encode(&into, fields) catch unreachable;
        self.dropped = self.dropped or drop;
        return bytes;
    }
};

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
