//! Adapter of the port `LedgerStore` over the ledger chosen in the standalone mode: read and written on the connection of
//! the user of the session (`PostgresAccessDirectory`), so the policies of the database see who writes. A change is kept
//! as what its events changed in the ledger in memory, in one transaction: the entity of each event is written as it is
//! now, or removed when it is gone; removing an account also keeps the legs it moved, the budgets, and drops its items and
//! rules. A ledger the user only reads refuses every change (`Denied`); so does a database that is no
//! longer claimed (`Unclaimed`), and one claimed again since the ledger was read asks for another reading (`Changed`). The
//! connection of the session does not come back once it fell: `Expired`, and the window goes back to Entrar.
//! It is the adapter of the port `LedgerParts` too: what a screen shows, read as the server reads it.
//!
//! The interface of `persistence/finance_ledger/`, for the rest of `persistence/` and for `persistence.zig`, which
//! gives it out.
const types = @import("infrastructure/persistence/finance_ledger/types.zig");
pub const FinanceLedger = types.FinanceLedger;
