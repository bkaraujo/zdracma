//! The Huffman code of HPACK (RFC 7541, Appendix B). It is canonical: the codes follow from the length of each symbol's
//! code, ordered by length and then by symbol, so only the lengths are written here and the rest is built in the
//! compile. Symbol 256 is EOS: never in a string, only the ones of its prefix pad the last byte.
const std = @import("std");
const Writer = std.Io.Writer;

/// The bytes hold no whole text: EOS, or a padding that is too long or not all ones.
pub const Error = error{InvalidHuffman};

/// Symbols with a code: the 256 bytes and `eos`.
const symbols = 257;
/// The symbol of the end of a string, which `decode` refuses: only the start of its code is used, as padding.
const eos = 256;
/// Bits of the longest code.
const longest = 30;

/// Bits of the code of each symbol.
const lengths = [symbols]u8{
    13, 23, 28, 28, 28, 28, 28, 28, 28, 24, 30, 28, 28, 30, 28, 28,
    28, 28, 28, 28, 28, 28, 30, 28, 28, 28, 28, 28, 28, 28, 28, 28,
    6,  10, 10, 12, 13, 6,  8,  11, 10, 10, 8,  11, 8,  6,  6,  6,
    5,  5,  5,  6,  6,  6,  6,  6,  6,  6,  7,  8,  15, 6,  12, 10,
    13, 6,  7,  7,  7,  7,  7,  7,  7,  7,  7,  7,  7,  7,  7,  7,
    7,  7,  7,  7,  7,  7,  7,  7,  8,  7,  8,  13, 19, 13, 14, 6,
    15, 5,  6,  5,  6,  5,  6,  6,  6,  5,  7,  7,  6,  6,  6,  5,
    6,  7,  6,  5,  5,  6,  7,  7,  7,  7,  7,  15, 11, 14, 13, 28,
    20, 22, 20, 20, 22, 22, 22, 23, 22, 23, 23, 23, 23, 23, 24, 23,
    24, 24, 22, 23, 24, 23, 23, 23, 23, 21, 22, 23, 22, 23, 23, 24,
    22, 21, 20, 22, 22, 23, 23, 21, 23, 22, 22, 24, 21, 22, 23, 23,
    21, 21, 22, 21, 23, 22, 23, 23, 20, 22, 22, 22, 23, 22, 22, 23,
    26, 26, 20, 19, 22, 23, 22, 25, 26, 26, 26, 27, 27, 26, 24, 25,
    19, 21, 26, 27, 27, 26, 27, 24, 21, 21, 26, 26, 28, 27, 27, 27,
    20, 24, 20, 21, 22, 21, 21, 23, 22, 22, 25, 25, 24, 24, 26, 23,
    26, 27, 26, 26, 27, 27, 27, 27, 27, 28, 27, 27, 27, 27, 27, 26,
    30,
};

/// The code in the two forms used: by symbol, to encode, and by length, to decode.
const Table = struct {
    codes: [symbols]u32,
    /// The symbols ordered by the length of their code, then by value.
    sorted: [symbols]u16,
    /// For each length: its first code, how many codes have it, and where they start in `sorted`.
    first: [longest + 1]u32,
    count: [longest + 1]u16,
    offset: [longest + 1]u16,
};

/// Built in the compile from `lengths`.
const table: Table = build();

// coverage: off
// Runs only at compile time: the coverage probe writes nothing there.
fn build() Table {
    @setEvalBranchQuota(100_000);
    var built: Table = .{ .codes = undefined, .sorted = undefined, .first = @splat(0), .count = @splat(0), .offset = @splat(0) };
    var code: u32 = 0;
    var next: u16 = 0;
    for (1..longest + 1) |length| {
        built.first[length] = code;
        built.offset[length] = next;
        for (0..symbols) |symbol| {
            if (lengths[symbol] != length) continue;
            built.codes[symbol] = code;
            built.sorted[next] = symbol;
            next += 1;
            built.count[length] += 1;
            code += 1;
        }
        code <<= 1;
    }
    return built;
}

/// Bytes of `text` once encoded.
pub fn encodedLength(text: []const u8) usize {
    var bits: usize = 0;
    for (text) |byte| bits += lengths[byte];
    return (bits + 7) / 8;
}

/// Writes `text` encoded, the last byte padded with ones.
pub fn encode(w: *Writer, text: []const u8) Writer.Error!void {
    var pending: u64 = 0;
    var count: u6 = 0;
    for (text) |byte| {
        const length: u6 = @intCast(lengths[byte]);
        pending = (pending << length) | table.codes[byte];
        count += length;
        while (count >= 8) {
            count -= 8;
            try w.writeByte(@truncate(pending >> count));
        }
    }
    if (count > 0) {
        const padding: u6 = 8 - count;
        try w.writeByte(@truncate((pending << padding) | ((@as(u64, 1) << padding) - 1)));
    }
}

/// Writes the text `input` encodes. Refuses a code longer than any, EOS, and padding that is longer than 7 bits or not
/// all ones.
pub fn decode(w: *Writer, input: []const u8) (Error || Writer.Error)!void {
    var code: u32 = 0;
    var length: usize = 0;
    for (input) |byte| {
        var bit: u4 = 8;
        while (bit > 0) {
            bit -= 1;
            code = (code << 1) | ((byte >> @intCast(bit)) & 1);
            length += 1;
            // The code is complete: some symbol matches within `longest` bits.
            const symbol = match(code, length) orelse continue;
            if (symbol == eos) return error.InvalidHuffman;
            try w.writeByte(@intCast(symbol));
            code = 0;
            length = 0;
        }
    }
    const ones = (@as(u32, 1) << @intCast(length)) - 1;
    if (length > 7 or code != ones) return error.InvalidHuffman;
}

/// The symbol whose code is `code`, of `length` bits; null when no code of that length is it.
fn match(code: u32, length: usize) ?u16 {
    const first = table.first[length];
    if (code < first or code - first >= table.count[length]) return null;
    return table.sorted[table.offset[length] + (code - first)];
}
