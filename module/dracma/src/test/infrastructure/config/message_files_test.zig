const std = @import("std");
const a = std.testing.allocator;
const io = std.testing.io;

const messages = @import("infrastructure/config/message_files.zig");

test "has the messages of the business in both languages" {
    const catalog = try messages.load(a, io, "application.yaml");
    defer catalog.deinit(a);
    var buffer: [128]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    const args = [_]@import("commons/i18n.zig").Arg{ .{ .name = "year", .value = .{ .plain = 2026 } }, .{ .name = "month", .value = .{ .code = 9 } } };
    try catalog.write(&w, .pt_BR, "ledger.closed", &args);
    try std.testing.expectEqualStrings("Posição fechada até 2026/09", w.buffered());
    try std.testing.expectEqualStrings("The transaction must sum to zero", catalog.template(.en_US, "transaction.balance.sum"));
}

test "looks for the configuration beside the binary" {
    try std.testing.expectError(error.FileNotFound, messages.load(a, io, null));
}

test "asks the configuration for the directory of the messages" {
    var arena: std.heap.ArenaAllocator = .init(a);
    defer arena.deinit();
    const allocator = arena.allocator();
    try std.testing.expectEqualStrings("x", try messages.directoryOf(allocator, "dracma:\n  i18n:\n    directory: x"));
    const wrong = [_][]const u8{ "", "web: 1", "dracma:\n  web: 1", "dracma:\n  i18n:\n    other: x", "dracma:\n  i18n:\n    directory: 1" };
    for (wrong) |text| {
        try std.testing.expectError(error.MissingDirectory, messages.directoryOf(allocator, text));
    }
}

test "takes a relative directory from where the configuration is" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const text = "dracma:\n  i18n:\n    directory: ../../../module/dracma/src/resources";
    try tmp.dir.writeFile(io, .{ .sub_path = "application.yaml", .data = text });
    const path = try std.fs.path.join(a, &.{ ".zig-cache", "tmp", &tmp.sub_path, "application.yaml" });
    defer a.free(path);
    const catalog = try messages.load(a, io, path);
    defer catalog.deinit(a);
    try std.testing.expectEqualStrings("R$", catalog.template(.en_US, "format.currency.symbol"));
}
