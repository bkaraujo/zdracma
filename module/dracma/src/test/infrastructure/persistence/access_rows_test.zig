const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const rows = @import("infrastructure/persistence/access_rows.zig");

const casa = "01010101-0101-4101-8101-010101010101";

test "the server's refusals become the errors of the port" {
    try equal(error.NotFound, rows.refused("P0002").?);
    try equal(error.AlreadyExists, rows.refused("23505").?);
    try equal(error.AlreadyExists, rows.refused("42710").?);
    try equal(error.Denied, rows.refused("42501").?);
    try equal(error.Conflict, rows.refused("40001").?);
    try equal(error.Conflict, rows.refused("40P01").?);
    try expect(rows.refused("08006") == null);
    try expect(rows.flag("t") and !rows.flag("f"));
}

test "the rows of access become the types of the domain, copied" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();

    const ledger = try rows.ledger(scratch, .{ casa, "Casa", "OWNER", "2" });
    try equalText("Casa", ledger.name);
    try equal(@as(u32, 2), ledger.members);
    const invitation = try rows.invitation(scratch, .{ casa, "Viagem", "Ana", "EDITOR" });
    try equalText("Ana", invitation.from);
    const member = try rows.member(scratch, .{ casa, "bruno", "Bruno", "READER", "t" });
    try expect(member.me and member.role == .reader);
    const pending = try rows.invited(scratch, .{ casa, "ana", "READER", "2026-12-19" });
    try equal(@as(u8, 19), pending.sent.day);
}

test "a row that is not of access is a bad row" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();

    try std.testing.expectError(error.BadRow, rows.ledger(scratch, .{ "x", "Casa", "OWNER", "2" }));
    try std.testing.expectError(error.BadRow, rows.ledger(scratch, .{ casa, "Casa", "ADMIN", "2" }));
    try std.testing.expectError(error.BadRow, rows.invited(scratch, .{ casa, "ana", "READER", "19/12" }));
    try std.testing.expectError(error.BadRow, rows.id("01010101"));
}

test "the adapter over the server builds its port" {
    const Directory = @import("infrastructure/persistence/postgres_access_directory.zig").PostgresAccessDirectory;
    var directory: Directory = .{ .gpa = gpa, .io = std.testing.io, .options = .{ .database = "dracma", .user = "dracma", .password = "" } };
    defer directory.deinit();
    const port = directory.directory();
    try expect(port.context == @as(*anyopaque, &directory));
}

test "the hash checked for a CPF that is not registered costs what the others do, and no password matches it" {
    const argon2 = std.crypto.pwhash.argon2;
    const access_directory = @import("infrastructure/persistence/server_access_directory.zig");
    const params = access_directory.hash_params;
    var head: [64]u8 = undefined;
    const cost = try std.fmt.bufPrint(&head, "$argon2id$v=19$m={d},t={d},p={d}$", .{ params.m, params.t, params.p });
    try std.testing.expect(std.mem.startsWith(u8, access_directory.no_hash, cost));
    const options: argon2.VerifyOptions = .{ .allocator = std.testing.allocator };
    try std.testing.expectError(error.PasswordVerificationFailed, argon2.strVerify(access_directory.no_hash, "segredo123", options, std.testing.io));
}
