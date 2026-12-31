//! One budget by year: what each account of income or expense is expected to move by month.
//!
//! The public API of `budget`: the files of `budget/` are private, and the build refuses them to the rest of the code (`layer`).
const rules_of = @import("domain/budget/rules.zig");
pub const budget_year = rules_of.budget_year;
pub const plans = rules_of.plans;
pub const save = rules_of.save;
pub const year_max = rules_of.year_max;
pub const year_min = rules_of.year_min;
const types = @import("domain/budget/types.zig");
pub const Budget = types.Budget;
pub const Budgets = types.Budgets;
pub const Item = types.Item;
