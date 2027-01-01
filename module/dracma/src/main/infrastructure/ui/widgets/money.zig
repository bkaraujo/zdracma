//! Money in cents, written the Brazilian way (`1.234,56`). The field types like a calculator: each digit enters on the
//! right (1, 2, 3 is 1,23), Backspace takes the last digit off, `-` flips the sign and `+` drops it; Control+C copies
//! the amount and Control+V reads one (`R$ -1.234,56`, `1234,5`, `12`).
//!
//! The interface of `widgets/money/`, read as `widgets.money`.
const money_of = @import("infrastructure/ui/widgets/money/money.zig");
pub const edit = money_of.edit;
pub const format = money_of.format;
pub const limit = money_of.limit;
pub const money = money_of.money;
pub const parse = money_of.parse;
const types = @import("infrastructure/ui/widgets/money/types.zig");
pub const Buffer = types.Buffer;
pub const Options = types.Options;
pub const Result = types.Result;
