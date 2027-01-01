//! Evolução: income and expense month by month in the year of the top bar, only the table: every account in a grid
//! (the months share the width and scroll sideways when they don't fit) with its total and average, an expense month
//! well above its average tinted as bad and well below as good. The average is of the months gone by since the first
//! with any movement, so a book started mid-year is not averaged with empty months. A click on a value marks it and
//! opens the panel of detail at the right: the path of its account from the root, what the value is (the month, the
//! total or the average, how many transactions and how much) and the transactions behind it, with a scroll bar always
//! in sight. The panel closes with Fechar.
//!
//! The interface of `screens/form/evolution/`, for the rest of `screens/`.
const evolutions = @import("infrastructure/ui/screens/form/evolution/evolution.zig");
pub const captionOf = evolutions.captionOf;
pub const tintOf = evolutions.tintOf;
const types = @import("infrastructure/ui/screens/form/evolution/types.zig");
pub const Asked = types.Asked;
pub const Evolution = types.Evolution;
