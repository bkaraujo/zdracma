const std = @import("std");
const equalText = std.testing.expectEqualStrings;

test "an account that is not in the ledger has no name and no path" {
    const replicas = @import("domain/replication/replica.zig");
    var replica = try replicas.Replica.init(std.testing.allocator, @splat(1), .{ @splat(11), @splat(12), @splat(13), @splat(14), @splat(15) });
    defer replica.deinit();

    const entries = @import("application/usecases/entries_use_case.zig");
    const use_case: entries.EntriesUseCase = .{ .ledger = &replica.ledger };
    try equalText("—", use_case.name(@splat(99)));
    try equalText("—", try use_case.path(std.testing.allocator, @splat(99)));
    try equalText("Despesas", use_case.name(@splat(15)));
}
