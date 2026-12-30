const std = @import("std");
const testing = std.testing;

const hpack = @import("protocol/http2/hpack/hpack.zig");
const huffman = @import("protocol/http2/hpack/huffman.zig");
const types = @import("protocol/http2/hpack/types.zig");
const Decoder = types.Decoder;
const Field = types.Field;

fn hex(comptime text: []const u8) [text.len / 2]u8 {
    var out: [text.len / 2]u8 = undefined;
    _ = std.fmt.hexToBytes(&out, text) catch unreachable;
    return out;
}

fn huffmanOf(text: []const u8) ![]u8 {
    var out = std.Io.Writer.Allocating.init(testing.allocator);
    errdefer out.deinit();
    try huffman.encode(&out.writer, text);
    try testing.expectEqual(out.written().len, huffman.encodedLength(text));
    return out.toOwnedSlice();
}

fn decodedOf(input: []const u8) ![]u8 {
    var out = std.Io.Writer.Allocating.init(testing.allocator);
    errdefer out.deinit();
    try huffman.decode(&out.writer, input);
    return out.toOwnedSlice();
}

test "Huffman: the strings of RFC 7541, C.4 and C.6, both ways" {
    const cases = [_]struct { text: []const u8, coded: []const u8 }{
        .{ .text = "www.example.com", .coded = &hex("f1e3c2e5f23a6ba0ab90f4ff") },
        .{ .text = "no-cache", .coded = &hex("a8eb10649cbf") },
        .{ .text = "custom-key", .coded = &hex("25a849e95ba97d7f") },
        .{ .text = "custom-value", .coded = &hex("25a849e95bb8e8b4bf") },
        .{ .text = "302", .coded = &hex("6402") },
        .{ .text = "private", .coded = &hex("aec3771a4b") },
    };
    for (cases) |case| {
        const coded = try huffmanOf(case.text);
        defer testing.allocator.free(coded);
        try testing.expectEqualSlices(u8, case.coded, coded);
        const text = try decodedOf(case.coded);
        defer testing.allocator.free(text);
        try testing.expectEqualStrings(case.text, text);
    }
}

test "Huffman: every byte goes and comes back; a whole last byte needs no padding" {
    var all: [256]u8 = undefined;
    for (&all, 0..) |*byte, value| byte.* = @intCast(value);
    const coded = try huffmanOf(&all);
    defer testing.allocator.free(coded);
    const text = try decodedOf(coded);
    defer testing.allocator.free(text);
    try testing.expectEqualSlices(u8, &all, text);

    // Eight codes of 5 bits: 40 bits, no padding.
    const even = try huffmanOf("aaaaaaaa");
    defer testing.allocator.free(even);
    try testing.expectEqual(@as(usize, 5), even.len);
    const empty = try huffmanOf("");
    defer testing.allocator.free(empty);
    try testing.expectEqual(@as(usize, 0), empty.len);
}

test "Huffman: EOS, padding longer than 7 bits and padding with zeros are refused" {
    try testing.expectError(error.InvalidHuffman, decodedOf(&hex("ffffffff")));
    try testing.expectError(error.InvalidHuffman, decodedOf(&hex("ff")));
    // `a` (00011) and three zeros.
    try testing.expectError(error.InvalidHuffman, decodedOf(&hex("18")));
}

const Expected = []const Field;

fn expectBlock(decoder: *Decoder, block: []const u8, expected: Expected) !void {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const fields = try decoder.decode(arena.allocator(), block, 1 << 20);
    try testing.expectEqual(expected.len, fields.len);
    for (expected, fields) |want, got| {
        try testing.expectEqualStrings(want.name, got.name);
        try testing.expectEqualStrings(want.value, got.value);
    }
}

fn decodeError(decoder: *Decoder, block: []const u8) !void {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    try testing.expectError(error.CompressionFailed, decoder.decode(arena.allocator(), block, 1 << 20));
}

const authority: Field = .{ .name = ":authority", .value = "www.example.com" };
const get_http = [_]Field{ .{ .name = ":method", .value = "GET" }, .{ .name = ":scheme", .value = "http" }, .{ .name = ":path", .value = "/" }, authority };
const with_cache = get_http ++ [_]Field{.{ .name = "cache-control", .value = "no-cache" }};
const custom = [_]Field{
    .{ .name = ":method", .value = "GET" },             .{ .name = ":scheme", .value = "https" },
    .{ .name = ":path", .value = "/index.html" },       authority,
    .{ .name = "custom-key", .value = "custom-value" },
};

test "HPACK: the requests of RFC 7541, C.3 and C.4, share one dynamic table" {
    var plain: Decoder = .init(testing.allocator, 4096);
    defer plain.deinit();
    try expectBlock(&plain, &hex("828684410f7777772e6578616d706c652e636f6d"), &get_http);
    try expectBlock(&plain, &hex("828684be58086e6f2d6361636865"), &with_cache);
    try expectBlock(&plain, &hex("828785bf400a637573746f6d2d6b65790c637573746f6d2d76616c7565"), &custom);
    try testing.expectEqual(@as(usize, 164), plain.table.size);

    var coded: Decoder = .init(testing.allocator, 4096);
    defer coded.deinit();
    try expectBlock(&coded, &hex("828684418cf1e3c2e5f23a6ba0ab90f4ff"), &get_http);
    try expectBlock(&coded, &hex("828684be5886a8eb10649cbf"), &with_cache);
    try expectBlock(&coded, &hex("828785bf408825a849e95ba97d7f8925a849e95bb8e8b4bf"), &custom);
}

test "HPACK: the responses of RFC 7541, C.5, evict from a table of 256" {
    var decoder: Decoder = .init(testing.allocator, 256);
    defer decoder.deinit();
    const location: Field = .{ .name = "location", .value = "https://www.example.com" };
    const date: Field = .{ .name = "date", .value = "Mon, 21 Oct 2013 20:13:21 GMT" };
    const private: Field = .{ .name = "cache-control", .value = "private" };
    try expectBlock(&decoder, &hex("4803333032580770726976617465611d4d6f6e2c203231204f637420323031332032303a31333a323120474d54" ++
        "6e1768747470733a2f2f7777772e6578616d706c652e636f6d"), &.{ .{ .name = ":status", .value = "302" }, private, date, location });
    try expectBlock(&decoder, &hex("4803333037c1c0bf"), &.{ .{ .name = ":status", .value = "307" }, private, date, location });
    try testing.expectEqual(@as(usize, 222), decoder.table.size);
    try expectBlock(&decoder, &hex("88c1611d4d6f6e2c203231204f637420323031332032303a31333a323220474d54c05a04677a69707738666f6f3d" ++
        "4153444a4b48514b425a584f5157454f50495541585157454f49553b206d61782d6167653d333630303b2076657273696f6e3d31"), &.{
        .{ .name = ":status", .value = "200" },                        private,
        .{ .name = "date", .value = "Mon, 21 Oct 2013 20:13:22 GMT" }, location,
        .{ .name = "content-encoding", .value = "gzip" },              .{ .name = "set-cookie", .value = "foo=ASDJKHQKBZXOQWEOPIUAXQWEOIU; max-age=3600; version=1" },
    });
    try testing.expectEqual(@as(usize, 215), decoder.table.size);
    try testing.expectEqual(@as(usize, 3), decoder.table.entries.items.len);
}

test "HPACK: literals never indexed, size updates first, and an entry larger than the table empties it" {
    var decoder: Decoder = .init(testing.allocator, 4096);
    defer decoder.deinit();
    // Never indexed, new name: password = secret.
    try expectBlock(&decoder, &hex("100870617373776f726406736563726574"), &.{.{ .name = "password", .value = "secret" }});
    try testing.expectEqual(@as(usize, 0), decoder.table.entries.items.len);
    // Size update to 0, then 256, then a literal with indexing of the name of `:path`.
    try expectBlock(&decoder, &hex("203fe101" ++ "4402" ++ "2f61"), &.{.{ .name = ":path", .value = "/a" }});
    try testing.expectEqual(@as(usize, 256), decoder.table.capacity);
    try testing.expectEqual(@as(usize, 1), decoder.table.entries.items.len);
    // A size update below the entries evicts them.
    try expectBlock(&decoder, &hex("20"), &.{});
    try testing.expectEqual(@as(usize, 0), decoder.table.size);
    // With room for nothing, an added entry is not kept.
    try expectBlock(&decoder, &hex("4402" ++ "2f62"), &.{.{ .name = ":path", .value = "/b" }});
    try testing.expectEqual(@as(usize, 0), decoder.table.entries.items.len);
}

test "HPACK: blocks that do not decode" {
    var decoder: Decoder = .init(testing.allocator, 4096);
    defer decoder.deinit();
    try decodeError(&decoder, &hex("80")); // index 0
    try decodeError(&decoder, &hex("be")); // index 62: an empty dynamic table
    try decodeError(&decoder, &hex("ff")); // the integer goes on past the end
    try decodeError(&decoder, &hex("ffffffffff0f")); // beyond 32 bits
    try decodeError(&decoder, &hex("ff808080808001")); // more continuation bytes than 32 bits need
    try decodeError(&decoder, &hex("40")); // literal with no name string
    try decodeError(&decoder, &hex("400561")); // name longer than the block
    try decodeError(&decoder, &hex("4081ff")); // name in Huffman that is not
    try decodeError(&decoder, &hex("3fe21f")); // size update above 4096
    try decodeError(&decoder, &hex("8220")); // size update after a field
}

test "HPACK: decoding without memory fails as such" {
    var decoder: Decoder = .init(testing.allocator, 4096);
    defer decoder.deinit();
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    for (0..2) |index| {
        var failing = std.testing.FailingAllocator.init(arena.allocator(), .{ .fail_index = index });
        try testing.expectError(error.OutOfMemory, decoder.decode(failing.allocator(), &hex("418cf1e3c2e5f23a6ba0ab90f4ff"), 1 << 20));
    }
}

test "HPACK: a small block that stands for more than the limit is refused, whatever writes its fields" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // One entry of 3000 bytes in the table, and then a byte for each repetition of it.
    const value: [3000]u8 = @splat('X');
    var block = std.Io.Writer.Allocating.init(a);
    try block.writer.writeAll("\x40\x01x");
    try hpack.writeInteger(&block.writer, 7, 0, value.len);
    try block.writer.writeAll(&value);
    try block.writer.splatByteAll(0xbe, 9);
    const size = 10 * hpack.entrySize(.{ .name = "x", .value = &value });
    // Fields literal, with and without indexing, and one of the table: each may be the one past the limit.
    const blocks = [_]struct { []const u8, usize }{ .{ block.written(), size }, .{ &hex("400161" ++ "0162"), 34 }, .{ &hex("000161" ++ "0162"), 34 } };
    for (blocks) |case| {
        var decoder: Decoder = .init(testing.allocator, 4096);
        defer decoder.deinit();
        _ = try decoder.decode(a, case[0], case[1]);
        var other: Decoder = .init(testing.allocator, 4096);
        defer other.deinit();
        try testing.expectError(error.TooLarge, other.decode(a, case[0], case[1] - 1));
    }
}

const many_a: [240]u8 = @splat('a');

test "HPACK: the encoder uses the static table and keeps no state" {
    var out = std.Io.Writer.Allocating.init(testing.allocator);
    defer out.deinit();
    const fields = [_]Field{
        .{ .name = ":method", .value = "GET" }, // whole: index 2
        .{ .name = ":path", .value = "/index.html" }, // whole: index 5, after a name-only match
        .{ .name = ":path", .value = "/x" }, // the name of index 4
        .{ .name = "x-a", .value = "\x00\x01" }, // new name; a value Huffman makes longer
        .{ .name = "location", .value = "https://www.example.com/" ++ &many_a }, // long: a multi-byte length
    };
    try hpack.encode(&out.writer, &fields);
    try testing.expectEqual(out.written().len, hpack.encodedLength(&fields));
    var decoder: Decoder = .init(testing.allocator, 4096);
    defer decoder.deinit();
    try expectBlock(&decoder, out.written(), &fields);
    try testing.expectEqual(@as(usize, 0), decoder.table.entries.items.len);
    try testing.expectEqual(@as(u8, 0x82), out.written()[0]);
    try testing.expectEqual(@as(u8, 0x85), out.written()[1]);
}

test "HPACK: integers of RFC 7541, C.1" {
    var out = std.Io.Writer.Allocating.init(testing.allocator);
    defer out.deinit();
    try hpack.writeInteger(&out.writer, 5, 0, 10);
    try hpack.writeInteger(&out.writer, 5, 0, 1337);
    try hpack.writeInteger(&out.writer, 7, 0, 42);
    try testing.expectEqualSlices(u8, &hex("0a1f9a0a2a"), out.written());
}
