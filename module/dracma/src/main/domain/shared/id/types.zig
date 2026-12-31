//! The types of `shared/id`. The functions are in `identifier.zig`; a type names the ones that are its methods.
const std = @import("std");

const identifier = @import("domain/shared/id/identifier.zig");

/// The bytes in the order the text writes them; compared with `eql`.
pub const Id = [16]u8;

/// Where the ids a use case makes come from; `sequence` repeats them, for tests and replays.
pub const Source = union(enum) {
    random: std.Io,
    sequence: *u32,

    pub const next = identifier.next;
};
