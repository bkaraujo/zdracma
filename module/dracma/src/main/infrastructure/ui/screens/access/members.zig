//! Livro e membros, after the prototype: the role of the user in the ledger open; its name (an owner or an editor
//! saves it); its members (the owner takes one out, any other member leaves); and, for the owner, Convidar (a CPF and
//! a role, from a list with a live filter), the invitations not answered yet (Cancelar convite) and Apagar livro, which
//! asks the name typed again. Taking out, leaving and removing are confirmed in a dialog.
//!
//! The interface of `screens/access/members/`, read as `screens.members`.
const members_of = @import("infrastructure/ui/screens/access/members/members.zig");
pub const build = members_of.build;
pub const invited = members_of.invited;
pub const overlays = members_of.overlays;
pub const renamed = members_of.renamed;
pub const revoked = members_of.revoked;
const types = @import("infrastructure/ui/screens/access/members/types.zig");
pub const Confirm = types.Confirm;
pub const Membership = types.Membership;
