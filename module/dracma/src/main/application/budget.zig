//! The budget of a year: `planning`, Orçamento as the screen shows it and what a cell of it writes; `BudgetUseCase`, the
//! budgets of a ledger in memory.
//!
//! The public API of `budget` in the application: the files of `application/budget/` are private, and the build refuses
//! them to the rest of the code (`layer`).
pub const planning = @import("application/budget/planning.zig");
const use_case = @import("application/budget/use_case.zig");
pub const BudgetUseCase = use_case.BudgetUseCase;
