//! Orçamento as the server computes it: what each account of income and expense plans month by month in a year, the
//! groups adding up their accounts, the year's total and what was realized the year before; the result (income less
//! expense) and the figures of the cards. And what a change of it writes: a month of an account (or the months after
//! it too), the realized of the year before copied, the year cleared; each the whole budget of the year, as the use
//! case of changes keeps it. The results live in `scratch` and borrow from the ledger: valid until it changes.
//!
//! The interface of `budget/planning/`, read as `budget.planning`.
const planning_use_case = @import("application/budget/planning/planning_use_case.zig");
pub const budgetPart = planning_use_case.budgetPart;
const types = @import("application/budget/planning/types.zig");
pub const Budget = types.Budget;
pub const Cell = types.Cell;
pub const Kind = types.Kind;
pub const PlanningUseCase = types.PlanningUseCase;
pub const Row = types.Row;
