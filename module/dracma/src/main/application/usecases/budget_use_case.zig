//! Use cases of the budget context: the rule decides (`domain/budget`), the ledger keeps.
const budgets = @import("domain/budget/budget.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const refusals = @import("domain/shared.zig").refusal;

/// Reads and writes the budgets of `ledger`, in memory, straight and with no event.
pub const BudgetUseCase = struct {
    ledger: *ledgers.Ledger,

    /// The budget of the year; empty when there is none.
    pub fn get(self: BudgetUseCase, year: u16) budgets.Budget {
        return self.ledger.budgets.get(year);
    }

    /// Replaces the whole year when the rule accepts it; a refusal keeps nothing.
    pub fn save(self: BudgetUseCase, budget: budgets.Budget) !refusals.Outcome(budgets.Budget) {
        const outcome = budgets.save(&self.ledger.chart, self.get(budget.year).items, budget);
        switch (outcome) {
            .done => |accepted| try self.ledger.budgets.put(accepted),
            .refused => {},
        }
        return outcome;
    }
};
