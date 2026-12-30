//! Stable identities of the parts of the screen: the id of a part is its parent's mixed with a key the app gives (a
//! name, or an index in a list), so it is the same from one frame to the next while the screen keeps its shape.
const std = @import("std");

/// The id of a part, a hash of the path of keys to it; `root` is the whole frame, and any other value is a part.
pub const Id = enum(u64) {
    root = 0,
    _,

    /// The part named `key` inside this one.
    pub fn child(self: Id, key: []const u8) Id {
        return @enumFromInt(std.hash.Wyhash.hash(@intFromEnum(self), key));
    }

    /// The part at `index` inside this one (a row of a list).
    pub fn at(self: Id, index: usize) Id {
        const bytes = std.mem.toBytes(@as(u64, index));
        return @enumFromInt(std.hash.Wyhash.hash(@intFromEnum(self) ^ 0x9E3779B97F4A7C15, &bytes));
    }
};
