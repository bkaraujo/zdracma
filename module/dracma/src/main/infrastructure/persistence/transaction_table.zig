//! Name and columns of the tables `transaction` and `transaction_split` of the database of the Java dracma; nothing
//! else. SQL never spells a name: it uses these constants.

pub const name = "transaction";

pub const id = "id_transaction";
/// In how many installments it was bought; 1 when paid at once.
pub const installments = "num_installment_total";
/// The day it was bought.
pub const posted = "dat_posted_on";
/// The original text, as of a bank; never changes.
pub const label = "txt_name";
pub const description = "txt_description";
pub const note = "txt_note";
pub const created = "tms_created_at";
pub const updated = "tms_updated_at";

/// The legs.
pub const Split = struct {
    pub const name = "transaction_split";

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
