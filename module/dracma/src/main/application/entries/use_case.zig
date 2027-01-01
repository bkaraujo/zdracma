//! Use cases of the screens of the entries (Extrato and Parcelamentos) as the server computes them: what each screen
//! shows of the ledger comes ready (names, paths, values, totals), so that a client only draws it and none differs from
//! another; and Lançar, what the screen sends turned into the transaction the ledger decides on (`ChangeUseCase`).
//! The results live in `scratch` and borrow from the ledger: valid until it changes.
//!
//! The interface of `entries/use_case/`, for the rest of `entries` and for `entries.zig`, which gives it out.
const entries_use_case = @import("application/entries/use_case/entries_use_case.zig");
pub const installmentsPart = entries_use_case.installmentsPart;
pub const launched = entries_use_case.launched;
pub const root_names = entries_use_case.root_names;
pub const statementPart = entries_use_case.statementPart;
const types = @import("application/entries/use_case/types.zig");
pub const CardTotal = types.CardTotal;
pub const Choice = types.Choice;
pub const EntriesUseCase = types.EntriesUseCase;
pub const Group = types.Group;
pub const Installments = types.Installments;
pub const Launch = types.Launch;
pub const LaunchOutcome = types.LaunchOutcome;
pub const Line = types.Line;
pub const MonthTotal = types.MonthTotal;
pub const Purchase = types.Purchase;
pub const Statement = types.Statement;
pub const StatementAccount = types.StatementAccount;
pub const StatementSpec = types.StatementSpec;
pub const Sums = types.Sums;
pub const ahead = types.ahead;
