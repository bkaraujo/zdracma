//! The dialog that writes a new entry (Lançar), as the web does: the date, the value, the description and the two
//! accounts it moves between, always realized; and, only here, in how many installments. An entry is edited in its
//! drawer (`statement_drawer.zig`).
//!
//! The interface of `screens/dialog/entry_form/`, for the rest of `screens/`.
const types = @import("infrastructure/ui/screens/dialog/entry_form/types.zig");
pub const Entry = types.Entry;
