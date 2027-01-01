//! Extrato: the month of the accounts with a statement that are checked, at once. At the left, what the figures and
//! the table count (realized, both, planned) and the accounts, with a box each, by group (Banco, Cartão de crédito,
//! Corretora) and their balance. At the right, saldo inicial, entradas, saídas and saldo final, and the entries: the
//! day, the accounts checked it moves, the category's path with the entry's title under it, the value, and a pencil and
//! a trash can. The name, or a click on the row, opens the drawer of the entry; the pencil opens it editing; the trash
//! can asks before it deletes. Lançar, in the top bar, writes a new one. It only draws the report of the Extrato
//! (`reported.zig`): in the client mode the server computes it.
//!
//! The interface of `screens/form/statement/`, for the rest of `screens/`.
const types = @import("infrastructure/ui/screens/form/statement/types.zig");
pub const Statement = types.Statement;
