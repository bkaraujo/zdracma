const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;

const wire = @import("infrastructure/http/wire/access_wire.zig");

test "a role goes and comes back as it was; none is no role" {
    const access = @import("domain/access/access.zig");
    for (std.enums.values(access.Role)) |role| try equal(role, wire.Role.of(role).role().?);
    try equal(@as(?access.Role, null), wire.Role.none.role());
}

test "a refusal travels as its kind and key" {
    const Refusal = @import("domain/shared/refusal.zig").Refusal;
    const back = wire.Refused.of(Refusal.notFound("access.denied")).refusal();
    try equal(@import("domain/shared/refusal.zig").Kind.not_found, back.kind);
    try equalText("access.denied", back.key);
}

test "a pending invitation travels its date as days" {
    const pending = wire.pendingOf(.{ .id = @splat(5), .login = "ana", .role = .reader, .sent = .{ .year = 1970, .month = 1, .day = 2 } });
    try equal(@as(i32, 1), pending.sent);
    try equal(wire.Role.reader, pending.role);
}
