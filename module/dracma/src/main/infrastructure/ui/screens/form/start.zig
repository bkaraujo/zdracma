//! Início: the money that came into and went out of the accounts of money (bank and cash) in the last months. Geral,
//! Entradas or Saídas; the figure of the period in large type, with what came in and went out; a pair of bars for
//! each month; and the period (this month, 3, 6 or 12 months). A card's purchase counts when its invoice is paid. The
//! eye hides the values.
//!
//! The interface of `screens/form/start/`, for the rest of `screens/`.
const start = @import("infrastructure/ui/screens/form/start/start.zig");
pub const captionOf = start.captionOf;
pub const note = start.note;
pub const signOf = start.signOf;
const types = @import("infrastructure/ui/screens/form/start/types.zig");
pub const Kind = types.Kind;
pub const Span = types.Span;
pub const Start = types.Start;
