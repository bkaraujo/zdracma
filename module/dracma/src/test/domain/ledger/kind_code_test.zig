const std = @import("std");
const equal = std.testing.expectEqual;

const kind = @import("domain/ledger/kind.zig");

test "a code names its type, and only the codes of the types do" {
    for (std.enums.values(kind.Type)) |t| try equal(t, kind.fromCode(kind.code(t)).?);
    try std.testing.expect(kind.fromCode("bank") == null);
    try std.testing.expect(kind.fromCode("") == null);
}
