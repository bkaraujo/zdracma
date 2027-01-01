//! The types of `importing/layout/santander`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const documents = @import("domain/importing.zig").document;
const Money = @import("domain/shared.zig").money.Money;
const santanders = @import("infrastructure/importing/layout/santander/santander.zig");

/// The movements read so far, line by line; the list lives in the arena `a`.
pub const Movements = struct {
    a: Allocator,
    list: std.ArrayList(documents.ParsedLine) = .empty,
    /// The first line of a description of two, waiting for its movement; empty when there is none.
    above: []const u8 = "",
    /// The movement waiting for the second line of its description.
    under: ?usize = null,

    pub const read = santanders.read;
};

/// The balances of the box at the top: what the movements add up to is the difference between them.
pub const Box = struct { opening: Money, closing: Money };
