const std = @import("std");

test "refuses what is not an amount" {
    const messages = @import("infrastructure/config/message_files.zig");
    const catalog = try messages.load(std.testing.allocator, std.testing.io, "application.yaml");
    defer catalog.deinit(std.testing.allocator);
    const file = catalog.file(.pt_BR);

    const money = @import("domain/shared/money.zig");
    try std.testing.expectEqual(money.Money.of(123456), money.parse("1.234,56", file).done);
    try std.testing.expectEqualStrings("money.invalid", money.parse("abc", file).refused.key);
    try std.testing.expectEqualStrings("money.decimals", money.parse("1,234", file).refused.key);
}
