//! The statement of an account that has one, with its subaccounts, by month or year; or of several such accounts at once
//! (`scoped`), each leg counted once even when an account and one of its subaccounts are both in it.
//!
//! The interface of `ledger/statement/`, read as `ledger.statement`.
const types = @import("domain/ledger/statement/types.zig");
pub const Figures = types.Figures;
pub const Line = types.Line;
pub const Show = types.Show;
pub const Statement = types.Statement;
const views = @import("domain/ledger/statement/view.zig");
pub const month = views.month;
pub const scoped = views.scoped;
pub const year = views.year;
