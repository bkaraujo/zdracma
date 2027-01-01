//! The types of `importing/layout/sicoob_entries`. The functions are in the other files of the directory; a type names
//! the ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const readers = @import("infrastructure/importing/layout/sicoob_entries/reader.zig");
const sicoob_entries = @import("infrastructure/importing/layout/sicoob_entries/sicoob_entries.zig");

/// A movement or a balance as it is written: its day, history and value, and the lines under it (`details`).
pub const Entry = struct {
    day: date.Date,
    history: []const u8,
    details: std.ArrayList([]const u8) = .empty,
    /// Empty until it comes.
    value: []const u8 = "",
    sign: []const u8 = "",

    pub const amount = sicoob_entries.amount;
    pub const signed = sicoob_entries.signed;
};

/// The entries read so far, line by line; they live in the arena `a`.
pub const Reader = struct {
    a: Allocator,
    /// The last day of the statement, which gives the year of a day written without it.
    last_day: date.Date,
    entries: std.ArrayList(Entry) = .empty,
    /// A value that came before its entry; empty when there is none.
    waiting: []const u8 = "",

    pub const read = readers.read;
};
