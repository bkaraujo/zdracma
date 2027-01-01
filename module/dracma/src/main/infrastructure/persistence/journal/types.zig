//! The types of `persistence/journal`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const std = @import("std");
const Io = std.Io;

const ids = @import("domain/shared.zig").id;
const journals = @import("infrastructure/persistence/journal/journal.zig");

/// `Corrupt` is told by `store.corrupt`, `Version` by `store.version`.
pub const Error = error{ Corrupt, Version, OtherLedger };

/// The journal open for writing: it owns the file and the lock, let go by `close`. `end` is where the next record goes.
pub const Journal = struct {
    io: Io,
    file: Io.File,
    ledger: ids.Id,
    generation: u64,
    end: u64,
    /// What keeps the other windows out (`claim`), once the ledger is loaded.
    lock: ?Io.File = null,
    /// A refused write may still be in the file, after `end`: it is cut out before the next one.
    torn: bool = false,
    /// The generation of a snapshot that already has all that this journal holds: it starts again, empty, under that one
    /// before anything else is written, since a journal older than the snapshot is not read.
    behind: ?u64 = null,

    pub const close = journals.close;
    pub const append = journals.append;
    pub const renew = journals.renew;
};

/// A journal just opened, and what was in it.
pub const Opened = struct {
    journal: Journal,
    /// The events, encoded, borrowing from `scratch`.
    payloads: []const []const u8,
    /// Bytes from the first record cut short or damaged on, taken out of the file; what the file was is kept beside it.
    discarded: u64,
};
