//! Orçamento: what each income and expense account plans month by month in the year of the top bar, the groups adding
//! up their accounts, with the year's total and what was realized the year before; the result (income less expense)
//! at the foot. Previsto and realizado in cards. A month of an account without subaccounts is edited in its own cell,
//! as in a spreadsheet (`ui/widgets/cell.zig`): Enter, Tab and the arrows save it and go to the next one, Control+Enter
//! saves it for the months after it too, Escape gives up, a click elsewhere saves it.
//!
//! The interface of `screens/form/budget/`, for the rest of `screens/`.
const types = @import("infrastructure/ui/screens/form/budget/types.zig");
pub const Budget = types.Budget;
