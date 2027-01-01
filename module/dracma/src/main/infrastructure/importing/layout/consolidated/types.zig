//! The types of `importing/layout/consolidated`. The functions are in the other files of the directory; a type names
//! the ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const documents = @import("domain/importing.zig").document;
const money = @import("domain/shared.zig").money;
const Money = money.Money;
const consolidated = @import("infrastructure/importing/layout/consolidated/consolidated.zig");

/// The movements read so far, line by line; the list lives in the arena `a`.
pub const Movements = struct {
    a: Allocator,
    /// The last day of the statement, which gives the year of a day written without it.
    last: date.Date,
    list: std.ArrayList(documents.ParsedLine) = .empty,
    opening: ?Money = null,
    closing: ?Money = null,
    /// The day of the movements that come next; null before the first.
    day: ?date.Date = null,

    pub const read = consolidated.read;
};
