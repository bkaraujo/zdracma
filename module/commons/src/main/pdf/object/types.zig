//! The types of `pdf/object`: the objects of a PDF and the reader of their syntax. The functions are in the other files of
//! the directory; a type names the ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const parsers = @import("pdf/object/parser.zig");
const values = @import("pdf/object/value.zig");

/// `Unreadable`: the document is broken, asks for something not read here, or would spend more than its budget.
pub const Error = error{Unreadable} || Allocator.Error;

/// A reference to another object, `number generation R` in the file.
pub const Ref = struct { number: u32, generation: u16 = 0 };

/// A key of a dictionary, without its slash, and its value.
pub const Entry = struct { key: []const u8, value: Value };

/// The entries in the order of the file; a key it doesn't have is `.null`.
pub const Dict = struct {
    entries: []const Entry = &.{},

    pub const get = values.get;
};

/// `raw` is as in the file: maybe encrypted, maybe filtered.
pub const Stream = struct { dict: Dict, raw: []const u8 };

/// An object, or part of one. The `as…` functions give zero or nothing when it is of another kind, so that a document
/// missing something reads as one where it is empty.
pub const Value = union(enum) {
    null,
    boolean: bool,
    number: f64,
    name: []const u8,
    string: []const u8,
    array: []const Value,
    dict: Dict,
    stream: Stream,
    ref: Ref,
    /// A word that is none of these: an operator of a content stream.
    word: []const u8,

    pub const asNumber = values.asNumber;
    pub const asIndex = values.asIndex;
    pub const asName = values.asName;
    pub const asString = values.asString;
    pub const asArray = values.asArray;
    pub const asDict = values.asDict;
};

/// Reads values from `bytes`, from `pos` on: of the file, of a content stream or of the map of a font.
pub const Parser = struct {
    a: Allocator,
    bytes: []const u8,
    pos: usize = 0,
    depth: u8 = 0,

    pub const done = parsers.done;
    pub const skip = parsers.skip;
    pub const take = parsers.take;
    pub const value = parsers.value;
};
