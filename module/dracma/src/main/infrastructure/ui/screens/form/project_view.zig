//! The project chosen on Projetos: its group and name with what can be done to it (arquivar, editar, novo item; or
//! reabrir when archived, with why it is read only), Previsto, Consumido and Saldo in cards, then what each group of
//! expense expects and spent, and each item with what it expects, what it used and how many entries it has. All of
//! it is the report of the project (`reported.zig`): in the client mode the server computes it.
//!
//! The interface of `screens/form/project_view/`, for the rest of `screens/`.
const project_view = @import("infrastructure/ui/screens/form/project_view/project_view.zig");
pub const bar = project_view.bar;
pub const part = project_view.part;
const types = @import("infrastructure/ui/screens/form/project_view/types.zig");
pub const Pressed = types.Pressed;
pub const View = types.View;
