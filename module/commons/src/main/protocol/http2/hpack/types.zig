//! The types of HPACK, the header compression that the client and the server share. The functions are in the other files
//! of the directory; a type names the ones that are its methods, so that `decoder.decode(...)` reaches `hpack.zig`.
const std = @import("std");

const hpack = @import("protocol/http2/hpack/hpack.zig");
const tables = @import("protocol/http2/hpack/table.zig");

/// One header field, pseudo-fields included. It only borrows its slices.
pub const Field = struct { name: []const u8, value: []const u8 };

/// Why a header block was not decoded.
pub const DecodeError = error{
    /// A block that does not decode: an index of no entry, an integer too large, a string past the end, bad Huffman,
    /// or a size update above the limit or after a field.
    CompressionFailed,
    /// The fields take more than the limit of `decode`.
    TooLarge,
    OutOfMemory,
};

/// The entries the peer's encoder added, newest last. Each entry owns one allocation holding its name and its value.
pub const DynamicTable = struct {
    gpa: std.mem.Allocator,
    entries: std.ArrayList(Field) = .empty,
    /// The sum of `hpack.entrySize` of the entries.
    size: usize = 0,
    /// The size the encoder set last, at most `limit`.
    capacity: usize,
    /// The size that the settings allow.
    limit: usize,

    pub const init = tables.init;
    pub const deinit = tables.deinit;
    pub const get = tables.get;
    pub const add = tables.add;
    pub const resize = tables.resize;
};

/// Reads the header blocks of a connection, all of them and in order: each may change the table the next one needs.
pub const Decoder = struct {
    table: DynamicTable,

    pub const init = hpack.init;
    pub const deinit = hpack.deinit;
    pub const decode = hpack.decode;
};

/// Where the reading of a header block is.
pub const Cursor = struct {
    bytes: []const u8,
    at: usize = 0,
};

/// How `hpack.encode` writes a field: the index of the static table with its name (0 without), and whether the value is
/// that entry's too.
pub const Plan = struct { index: usize, whole: bool };

/// Makes the header blocks of a connection.
pub const Encoder = struct {
    /// The peer was told that its table holds nothing of ours.
    dropped: bool = false,

    pub const block = hpack.encodeBlock;
};

/// The bytes hold no whole text: EOS, or a padding that is too long or not all ones.
pub const HuffmanError = error{InvalidHuffman};

/// Symbols with a Huffman code: the 256 bytes and the end of a string.
pub const huffman_symbols = 257;
/// Bits of the longest Huffman code.
pub const huffman_longest = 30;

/// The Huffman code in the two forms used: by symbol, to encode, and by length, to decode.
pub const HuffmanTable = struct {
    codes: [huffman_symbols]u32,
    /// The symbols ordered by the length of their code, then by value.
    sorted: [huffman_symbols]u16,
    /// For each length: its first code, how many codes have it, and where they start in `sorted`.
    first: [huffman_longest + 1]u32,
    count: [huffman_longest + 1]u16,
    offset: [huffman_longest + 1]u16,
};
