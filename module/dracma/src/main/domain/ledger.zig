// imports: 11
//! The ledger of one owner: `Ledger`, everything it has in memory; `chart`, its accounts, how they are edited and
//! excluded; `kind`, the natures and types of the accounts; `transaction`, what moves value between them; `installment`,
//! the purchases in installments; `closing`, what the closed month and the frozen accounts refuse; `period`, what legs
//! do to balances over a period; `statement`, the statement of accounts by month or year; `budgets`, `projects` and
//! `rules`, what the ledger keeps for the contexts `budget`, `projects` and `importing`, whose rules decide over it.
//!
//! The public API of `ledger`: the files of `domain/ledger/` are private, and the build refuses them to the rest of the
//! code (`layer`).
pub const budgets = @import("domain/ledger/budgets.zig");
pub const chart = @import("domain/ledger/chart.zig");
pub const closing = @import("domain/ledger/closing.zig");
pub const installment = @import("domain/ledger/installment.zig");
pub const kind = @import("domain/ledger/kind.zig");
pub const period = @import("domain/ledger/period.zig");
pub const projects = @import("domain/ledger/projects.zig");
pub const rules = @import("domain/ledger/rules.zig");
pub const statement = @import("domain/ledger/statement.zig");
pub const transaction = @import("domain/ledger/transaction.zig");
const types = @import("domain/ledger/types.zig");
pub const Ledger = types.Ledger;
pub const MonthTotal = types.MonthTotal;
