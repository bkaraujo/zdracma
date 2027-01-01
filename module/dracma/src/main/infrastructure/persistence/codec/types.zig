//! The types of `persistence/codec`. The functions are in `codec.zig`; a type names the ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;

const codec = @import("infrastructure/persistence/codec/codec.zig");

/// Why the bytes are no event: `Truncated` when they end too soon, `Trailing` when some are left over, `Invalid` for a
/// value out of what its type takes.
pub const DecodeError = error{ UnknownVersion, UnknownEvent, Truncated, Trailing, Invalid } || Allocator.Error;
/// `Invalid` is a text longer than `text_max`, or a list whose length does not fit in a `u16`.
pub const EncodeError = error{Invalid} || Writer.Error;

/// Reads the values in order: `rest` is what was not read yet, and the lists are allocated in `scratch`.
pub const Decoder = struct {
    rest: []const u8,
    scratch: Allocator,

    pub const int = codec.int;
    pub const read = codec.read;
};
