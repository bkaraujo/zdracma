//! The types of `persistence/finance_ledger`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const finance_ledger = @import("infrastructure/persistence/finance_ledger/finance_ledger.zig");
const Directory = @import("infrastructure/persistence/postgres_access_directory.zig").PostgresAccessDirectory;

/// The adapter: it borrows the directory of the session, and remembers how the ledger was read, for the writes.
pub const FinanceLedger = struct {
    directory: *Directory,
    /// The store of the changes, when this one reads over the twin directory: what is read is noted there. The two never
    /// run on the same ledger at once: the app opens one only when no change is on its way.
    of: ?*FinanceLedger = null,
    /// Whether the user of the session writes in the ledger read last.
    writable: bool = false,
    /// Which claim of the database (`Holder.taken`) the ledger was read last under.
    claimed: u32 = 0,

    pub const store = finance_ledger.store;
    pub const parts = finance_ledger.parts;
    pub const load = finance_ledger.load;
    pub const read = finance_ledger.read;
};
