//! The drawer of an entry: it comes in from the right over the statement, and goes back the same way. At its top the
//! title, Editar and Excluir (Salvar and Cancelar while editing); then Data, Valor, Situação, Parcelas and the year whose
//! lines show; the lines (Pernas), each with Vincular, Estornar and Excluir; the reversals and refunds (Estornos), each
//! with Excluir; and the note (Anotação). Editar frees the title, the mark, the note and the lines, there
//! (`entry_edit.zig`); Excluir asks first (`entry_removal.zig`). What it shows is the report of the entry
//! (`form/reported.zig`): in the client mode the server computes it.
//!
//! The interface of `screens/dialog/statement_drawer/`, for the rest of `screens/`.
const statement_drawer = @import("infrastructure/ui/screens/dialog/statement_drawer/statement_drawer.zig");
pub const coming = statement_drawer.coming;
pub const going = statement_drawer.going;
const types = @import("infrastructure/ui/screens/dialog/statement_drawer/types.zig");
pub const Drawer = types.Drawer;
