//! Name and columns of the table `ledger` of the database of the Java dracma.

pub const name = "ledger";

/// The ledger V1 of the Java writes, the only one: every account, project and budget belongs to it, and every read that no
/// row of it bounds already (the roots, the budget of a year, the reports) keeps to it.
pub const current = "00000000-0000-0000-0000-000000000000";

pub const id = "id_ledger";
/// The last day of the month closed; null, the ledger is open.
pub const closed = "dat_closed_until";
