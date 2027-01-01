//! The methods of `Window`.
const types = @import("application/reporting/overview/types.zig");
const Window = types.Window;
const Money = @import("domain/shared.zig").money.Money;

pub fn average(self: Window, values: [12]Money) Money {
    if (self.end <= self.first) return .zero;
    var total: Money = .zero;
    for (values[self.first..self.end]) |value| total = total.plus(value);
    return total.halfUp(@intCast(self.end - self.first));
}
