//! Columns of the table `account`, the same in the database of the Java dracma and in `finance`; nothing else.

/// The ledger of the account: `ledger_table.current`.
pub const ledger = "cod_ledger";
/// The id of the account, a UUID.
pub const id = "id_account";
/// The order of first write, unique in the ledger.
pub const sequence = "num_sequence";
/// The account it is under; `NULL` for one at the top of the chart.
pub const parent = "cod_parent";
/// The name of the account.
pub const label = "txt_name";
/// The code of the type: `BANK`, `ASSET`...
pub const kind = "txt_type";
/// Always 0 here: the opening balance is not kept by this chart.
pub const opening_equity = "flg_opening_equity";
/// Days of closing and of payment of a card.
pub const closing_day = "num_closing_day";
pub const due_day = "num_due_day";
/// When the row was made; `account_row_mapper.zig` gives the server's `now`.
pub const created = "tms_created_at";
/// When the row was last written; `account_row_mapper.zig` gives the server's `now`.
pub const updated = "tms_updated_at";
/// The account, and every account below it, takes no new transaction.
pub const inactive = "flg_inactive";
