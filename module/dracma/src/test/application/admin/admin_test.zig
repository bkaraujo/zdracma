const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const admin = @import("application/admin.zig").sudo;

test "only the CPFs listed are administrators, with their dots and dash or without them; one that is no CPF is no one" {
    const admins = [_][]const u8{ "", "bruno", "529.982.247-25", "11144477735" };
    try expect(admin.allowed(&admins, "52998224725"));
    try expect(admin.allowed(&admins, "11144477735"));
    try expect(!admin.allowed(&admins, "39053344705"));
    try expect(!admin.allowed(&admins, ""));
    try expect(!admin.allowed(&.{}, "52998224725"));
    // The initial administrator needs no list.
    try expect(admin.allowed(&.{}, "00000000000"));
}

test "the mode lasts its time from when it was entered, never past it" {
    const until = admin.until(1_000, admin.default_sudo_ms);
    try equal(@as(i64, 1_000 + 15 * 60_000), until);
    try expect(admin.active(until, until - 1));
    try expect(!admin.active(until, until));
    try expect(!admin.active(0, 0));
    try equal(@as(i64, std.math.maxInt(i64)), admin.until(1, std.math.maxInt(u64)));
}

test "an empty password is refused before it is checked" {
    try std.testing.expectEqualStrings("admin.password.empty", admin.checkPassword("").?.key);
    try expect(admin.checkPassword("segredo123") == null);
}

test "wrong passwords: no wait up to the limit, then 1 s doubling up to 15 minutes" {
    try equal(@as(i64, 0), admin.waitAfter(4, 5));
    try equal(@as(i64, 1_000), admin.waitAfter(5, 5));
    try equal(@as(i64, 4_000), admin.waitAfter(7, 5));
    try equal(admin.max_wait_ms, admin.waitAfter(100, 5));
}
