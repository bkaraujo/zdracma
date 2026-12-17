//! Use cases of the replication (events, snapshot, reduction between devices) context. None yet: they come with the screens that need them.
const ledgers = @import("domain/ledger/ledger.zig");

pub const ReplicationUseCase = struct {
    ledger: *ledgers.Ledger,
};
