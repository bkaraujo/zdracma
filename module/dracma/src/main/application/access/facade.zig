//! Driving port of the screens of access (Entrar, Criar usuário, Escolher livro, Livro e membros): everything they ask,
//! in one place. A write answers what was refused, or null; a storage that fails is refused as `storage.unavailable`.
//! A list that cannot be read is an error, which the screen says.
//!
//! The interface of `access/facade/`, for the rest of `access` and for `access.zig`, which gives it out.
const types = @import("application/access/facade/types.zig");
pub const AccessFacade = types.AccessFacade;
pub const Reach = types.Reach;
pub const Removal = types.Removal;
pub const SignedIn = types.SignedIn;
