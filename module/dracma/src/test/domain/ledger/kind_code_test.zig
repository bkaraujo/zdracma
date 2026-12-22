const std = @import("std");
const equal = std.testing.expectEqual;

test "a code names its type, and only the codes of the types do" {
    const kind = @import("domain/ledger/kind.zig");
    for (std.enums.values(kind.Type)) |t| try equal(t, kind.fromCode(kind.code(t)).?);
    try std.testing.expect(kind.fromCode("bank") == null);
    try std.testing.expect(kind.fromCode("") == null);
}
