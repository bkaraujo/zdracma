//! The methods of `Project`.
const types = @import("application/records/use_case/types.zig");
const Project = types.Project;
const Money = @import("domain/shared.zig").money.Money;

pub fn balance(self: Project) Money {
    return self.expected.minus(self.used);
}
