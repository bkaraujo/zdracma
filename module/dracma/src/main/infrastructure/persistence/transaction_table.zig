//! Columns of the tables `transaction` and `transaction_split`, the same in the database of the Java dracma and in
//! `finance`; nothing else.

/// The id of the transaction, a UUID.
pub const id = "id_transaction";
/// In how many installments it was bought; 1 when paid at once.
pub const installments = "num_installment_total";
/// The day it was bought.
pub const posted = "dat_posted_on";
/// The original text, as of a bank; never changes.
pub const label = "txt_name";
/// The description of the transaction; `NULL` without one.
pub const description = "txt_description";
/// The note of the transaction; `NULL` without one.
pub const note = "txt_note";
/// When the row was made; `transaction_row_mapper.zig` gives the server's `now`.
pub const created = "tms_created_at";
/// When the row was last written; `transaction_row_mapper.zig` gives the server's `now`.
pub const updated = "tms_updated_at";

/// The legs.
pub const Split = struct {
    pub const id = "id_split";
    pub const transaction = "cod_transaction";
    pub const account = "cod_account";
    /// The position in the transaction.
    pub const position = "num_split";
    /// Signed: positive comes in, negative goes out.
    pub const amount = "dec_amount";
    pub const installment = "num_installment";
    pub const due = "dat_installment_due";
    pub const realized = "flg_realized";
    /// 0 a purchase, 1 a reversal, 2 a refund.
    pub const reversal = "flg_reversal";
    pub const memo = "txt_memo";
    /// The item of a project the leg is on.
    pub const item = "cod_item";
    pub const created = "tms_created_at";
    pub const updated = "tms_updated_at";
};
