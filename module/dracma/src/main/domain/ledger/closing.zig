//! What the closed month and the frozen accounts refuse (`LedgerTransactionRules` of the Java).
//!
//! The interface of `ledger/closing/`, read as `ledger.closing`.
const allows = @import("domain/ledger/closing/allow.zig");
pub const allowCreate = allows.allowCreate;
pub const allowReverse = allows.allowReverse;
pub const allowSent = allows.allowSent;
pub const allowUpdate = allows.allowUpdate;
pub const itemsRefusal = allows.itemsRefusal;
const days = @import("domain/ledger/closing/open.zig");
pub const daysRefusal = days.daysRefusal;
pub const open = days.open;
pub const openDay = days.openDay;
pub const periodRefusal = days.periodRefusal;
const sames = @import("domain/ledger/closing/same.zig");
pub const sameClosed = sames.sameClosed;
pub const sameMovement = sames.sameMovement;
