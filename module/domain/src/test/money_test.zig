const std = @import("std");
const money = @import("money.zig");
const messages = @import("messages.zig");

test "refuses what is not an amount" {
    const catalog = try messages.load(std.testing.allocator, std.testing.io, "application.yaml");
    defer catalog.deinit(std.testing.allocator);
    const file = catalog.file(.pt_BR);
    try std.testing.expectEqual(money.Money.of(123456), money.parse("1.234,56", file).done);
    try std.testing.expectEqualStrings("money.invalid", money.parse("abc", file).refused.key);
    try std.testing.expectEqualStrings("money.decimals", money.parse("1,234", file).refused.key);
}
