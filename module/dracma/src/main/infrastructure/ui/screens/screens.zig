//! The screens of the app: what each shows in the top bar, its state and its frame. Without a book (no place on disk)
//! the screens of the ledger show why; with an empty one, the ones that only read it (Início, Parcelamentos, Evolução,
//! Patrimônio) show how to start.
//!
//! The interface of `screens/screens/`, for the rest of `screens/` and for `screens.zig`, which gives it out.
pub const Context = @import("infrastructure/ui/screens/context.zig").Context;
const screens = @import("infrastructure/ui/screens/screens/screens.zig");
pub const in_use = screens.in_use;
pub const top = screens.top;
const types = @import("infrastructure/ui/screens/screens/types.zig");
pub const Screens = types.Screens;
pub const unopened = types.unopened;
