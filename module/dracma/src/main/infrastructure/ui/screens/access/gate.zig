//! The gate of the standalone mode, after the prototype: before the menu, the window shows Entrar (or Criar usuário),
//! then Escolher livro; once a ledger is chosen, the shell opens on it. The user of the session and the ledger open
//! are kept here, and so are the lists of the screens of access, read again only when something changed.
//!
//! The interface of `screens/access/gate/`, read as `screens.gate`.
const gates = @import("infrastructure/ui/screens/access/gate/gate.zig");
pub const expired_key = gates.expired_key;
const types = @import("infrastructure/ui/screens/access/gate/types.zig");
pub const Forms = types.Forms;
pub const Gate = types.Gate;
pub const Here = types.Here;
pub const Kept = types.Kept;
pub const Lists = types.Lists;
pub const Opened = types.Opened;
pub const Phase = types.Phase;
