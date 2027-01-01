//! Loading a ledger from the snapshot and the journal, and compacting the journal into a snapshot.
//! `snapshot.bin` = `DRS1`, version, reserved, ledger, generation, CRC-32, size; then the key of the last event and
//! the records of the state.
//!
//! The interface of `persistence/snapshot/`, read as `persistence.snapshot`.
const snapshots = @import("infrastructure/persistence/snapshot/snapshot.zig");
pub const compact = snapshots.compact;
pub const file_name = snapshots.file_name;
pub const load = snapshots.load;
const types = @import("infrastructure/persistence/snapshot/types.zig");
pub const Loaded = types.Loaded;
