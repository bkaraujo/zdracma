//! The edit of an entry inside its drawer: the title, the mark of realized, the note and its lines, each a value
//! from one account into another on a day, in an installment, with an item (a memo) and an item of a project. The
//! accounts and the project filter as they are typed. A line of a closed month stays as it is. Salvar writes the
//! whole entry at once; what the ledger refuses shows in the drawer.
//!
//! The interface of `screens/dialog/entry_edit/`, for the rest of `screens/`.
const entry_edit = @import("infrastructure/ui/screens/dialog/entry_edit/entry_edit.zig");
pub const widths = entry_edit.widths;
const types = @import("infrastructure/ui/screens/dialog/entry_edit/types.zig");
pub const Edit = types.Edit;
pub const List = types.List;
pub const Row = types.Row;
