const std = @import("std");
const equalText = std.testing.expectEqualStrings;

const entries = @import("application/usecases/entries_use_case.zig");
const replicas = @import("domain/replication/replica.zig");

test "an account that is not in the ledger has no name and no path" {
    var replica = try replicas.Replica.init(std.testing.allocator, @splat(1), .{ @splat(11), @splat(12), @splat(13), @splat(14), @splat(15) });
    defer replica.deinit();
    const use_case: entries.EntriesUseCase = .{ .ledger = &replica.ledger };
    try equalText("—", use_case.name(@splat(99)));
    try equalText("—", try use_case.path(std.testing.allocator, @splat(99)));
    try equalText("Despesas", use_case.name(@splat(15)));
}
