//! Use case of the drawer of an entry (Extrato and Parcelamentos): what it shows comes ready (lines, names, years,
//! choices), and what it sends back (Salvar, Estornar, taking a reversal back) is turned into what the ledger decides on.
//! The results live in `scratch` and borrow from the ledger: valid until it changes.
//!
//! The interface of `entries/drawer/`, read as `entries.drawer`.
const drawer_use_case = @import("application/entries/drawer/drawer_use_case.zig");
pub const edited = drawer_use_case.edited;
pub const itemName = drawer_use_case.itemName;
pub const of = drawer_use_case.of;
pub const part = drawer_use_case.part;
pub const reversing = drawer_use_case.reversing;
pub const seenRow = drawer_use_case.seenRow;
pub const sheet = drawer_use_case.sheet;
pub const undoing = drawer_use_case.undoing;
pub const yearsOf = drawer_use_case.yearsOf;
const types = @import("application/entries/drawer/types.zig");
pub const Drawer = types.Drawer;
pub const Edit = types.Edit;
pub const EditedLine = types.EditedLine;
pub const Outcome = types.Outcome;
pub const Row = types.Row;
pub const Seen = types.Seen;
pub const Sheet = types.Sheet;
pub const Year = types.Year;
