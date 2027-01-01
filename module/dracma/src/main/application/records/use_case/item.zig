//! The methods of `Item`.
const types = @import("application/records/use_case/types.zig");
const Item = types.Item;
const Money = @import("domain/shared.zig").money.Money;

pub fn balance(self: Item) Money {
    return self.expected.minus(self.used);
}
