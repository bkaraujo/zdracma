//! The types of `platform/xkb/compose`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const std = @import("std");

const xcursor = @import("infrastructure/ui/platform/linux/xcursor.zig");
const compose = @import("infrastructure/ui/platform/xkb/compose/compose.zig");

/// The keys of a sequence at most: longer ones are not read.
pub const max_keys = 8;

/// The keysyms to type, in order, and the UTF-8 they give; both in the arena of the table.
pub const Sequence = struct { keys: []const u32, text: []const u8 };

/// Where the files are: the system's directory (`/usr/share/X11/locale`), the home, and the locale's file (its path
/// from the system's directory, as `compose.dir` says), for `%S`, `%H` and `%L`.
pub const Places = struct { system: []const u8, home: ?[]const u8 = null, locale: ?[]const u8 = null };

/// The sequences, sorted by their keys (`lowerBound` needs it); none is the beginning of another.
pub const Table = struct {
    sequences: []const Sequence = &.{},

    pub const load = compose.load;
    pub const lowerBound = compose.lowerBound;
};

/// What a key pressed did to the sequence being typed.
pub const Status = union(enum) {
    /// The key is not part of a sequence (or is a modifier): it types as it is.
    nothing,
    /// The key starts or goes on with a sequence: it types nothing yet.
    composing,
    /// The last key of a sequence: it types this.
    composed: []const u8,
    /// The key fits no sequence of the ones begun: they are dropped, and the key types as it is.
    cancelled,
};

/// The sequence being typed: its first `len` keys are in `keys`.
pub const State = struct {
    table: Table,
    keys: [max_keys]u32 = undefined,
    len: usize = 0,

    pub const feed = compose.feed;
};

/// What reading a file and the ones it includes shares: `list` gets the sequences as they come, not sorted.
pub const Reading = struct { reader: xcursor.Reader, places: Places, list: *std.ArrayList(Sequence) };
