//! The types of `persistence/snapshot`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const replicas = @import("domain/replication.zig").replica;
const journals = @import("infrastructure/persistence/journal.zig");
const snapshots = @import("infrastructure/persistence/snapshot/snapshot.zig");

/// A ledger open in this window: its journal, locked until `deinit`, and its state. `discarded` is how many bytes the
/// journal had after its last whole record.
pub const Loaded = struct {
    journal: journals.Journal,
    /// Null until the event that creates the ledger.
    replica: ?replicas.Replica,
    discarded: u64,

    pub const deinit = snapshots.deinit;
};

/// What `snapshot.bin` holds: its generation and, after the header, the key and the records; `body` is null without the
/// file.
pub const Snapshot = struct { generation: u64 = 0, body: ?[]const u8 = null };
