//! Name and columns of the table `account` of the database of the Java dracma; nothing else. SQL never spells a name:
//! it uses these constants.

pub const name = "account";

/// The ledger of the account: `ledger_table.current`.
pub const ledger = "cod_ledger";
pub const id = "id_account";
/// The order of first write, unique in the ledger.
pub const sequence = "num_sequence";
pub const parent = "cod_parent";
pub const label = "txt_name";
/// The code of the type: `BANK`, `ASSET`...
pub const kind = "txt_type";
/// Always 0 here: the opening balance is not kept by this chart.
pub const opening_equity = "flg_opening_equity";
/// Days of closing and of payment of a card.
pub const closing_day = "num_closing_day";
pub const due_day = "num_due_day";
pub const created = "tms_created_at";
pub const updated = "tms_updated_at";
/// The account, and every account below it, takes no new transaction.
pub const inactive = "flg_inactive";

/// What points at an account: the table and its column.
pub const Use = struct { table: []const u8, column: []const u8 };

pub const uses = [_]Use{
    .{ .table = "transaction_split", .column = "cod_account" },
    .{ .table = "budget_item", .column = "cod_account" },
    .{ .table = "category_rule", .column = "cod_account" },
    .{ .table = "project_item", .column = "cod_account" },
};
