const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const AccessUseCase = @import("application/usecases/access_use_case.zig").AccessUseCase;
const memory = @import("memory_access.zig");

fn key(refused: anytype) []const u8 {
    return if (refused) |found| found.key else "";
}

test "signing in checks the form, then asks the directory" {
    var store: memory.MemoryAccess = .{};
    const use_case: AccessUseCase = .{ .directory = store.directory() };

    try equalText("access.sign_in.empty", (try use_case.signIn("", "x")).refused.key);
    try equalText("access.sign_in.refused", (try use_case.signIn("bruno", "errada")).refused.key);
    try equalText("access.sign_in.refused", (try use_case.signIn("bruno_with_a_login_far_longer_than_any_role_of_postgresql_may_have", "x")).refused.key);
    try equalText("Bruno Araújo", (try use_case.signIn(" Bruno ", "segredo123")).done.name);
    try expect(store.signed);
    use_case.signOut();
    try expect(!store.signed);
    store.fails = error.NoDatabase;
    try std.testing.expectError(error.NoDatabase, use_case.signIn("bruno", "segredo123"));
}

test "creating a user maps what the directory refuses" {
    var store: memory.MemoryAccess = .{};
    const use_case: AccessUseCase = .{ .directory = store.directory() };
    const user: @import("domain/access/access.zig").NewUser = .{ .login = "ana", .name = "Ana", .password = "segredo123", .repeat = "segredo123" };

    try equalText("access.login.invalid", key(try use_case.createUser(.{ .login = "", .name = "", .password = "", .repeat = "" })));
    try expect(try use_case.createUser(user) == null);
    store.fails = error.AlreadyExists;
    try equalText("access.user.exists", key(try use_case.createUser(user)));
    store.fails = error.Denied;
    try equalText("access.denied", key(try use_case.createUser(user)));
    store.fails = error.NotFound;
    try equalText("access.denied", key(try use_case.createUser(user)));
    store.fails = error.NoDatabase;
    try std.testing.expectError(error.NoDatabase, use_case.createUser(user));
    try equal(@as(u32, 1), store.writes);
}

test "a new ledger is named as none of the others of the user" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var store: memory.MemoryAccess = .{};
    const use_case: AccessUseCase = .{ .directory = store.directory() };

    try equalText("access.ledger.name.taken", key(try use_case.createLedger(arena.allocator(), "casa")));
    try expect(try use_case.createLedger(arena.allocator(), " Viagem ") == null);
    store.fails = error.Denied;
    try equalText("access.denied", key(try use_case.createLedger(arena.allocator(), "Viagem")));
    try equal(@as(u32, 1), store.writes);
}

test "the lists come from the directory as they are" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var store: memory.MemoryAccess = .{};
    const use_case: AccessUseCase = .{ .directory = store.directory() };
    const scratch = arena.allocator();

    try equalText("Casa", (try use_case.ledgers(scratch))[0].name);
    try equalText("Viagem", (try use_case.invitations(scratch))[0].ledger);
    try expect((try use_case.members(scratch, memory.casa))[0].me);
    try equalText("ana", (try use_case.pending(scratch, memory.casa))[0].login);
}

test "invitations ask a role an invitation may give" {
    var store: memory.MemoryAccess = .{};
    const use_case: AccessUseCase = .{ .directory = store.directory() };

    try equalText("access.invite.role", key(try use_case.invite(memory.casa, "ana", null)));
    try equalText("access.invite.role", key(try use_case.invite(memory.casa, "ana", .owner)));
    try expect(try use_case.invite(memory.casa, " ana ", .reader) == null);
    try equal(@import("domain/access/access.zig").Role.reader, store.last_role.?);
    store.fails = error.NotFound;
    try equalText("access.invite.no_user", key(try use_case.invite(memory.casa, "ana", .editor)));
    store.fails = error.AlreadyExists;
    try equalText("access.invite.exists", key(try use_case.invite(memory.casa, "ana", .editor)));
}

test "answering, revoking and taking out say when the thing is gone" {
    var store: memory.MemoryAccess = .{};
    const use_case: AccessUseCase = .{ .directory = store.directory() };

    try expect(try use_case.answer(@splat(3), true) == null);
    try expect(try use_case.revoke(@splat(5)) == null);
    try expect(try use_case.removeMember(memory.casa, memory.bruno) == null);
    store.fails = error.NotFound;
    try equalText("access.invitation.gone", key(try use_case.answer(@splat(3), false)));
    try equalText("access.invitation.gone", key(try use_case.revoke(@splat(5))));
    try equalText("access.member.gone", key(try use_case.removeMember(memory.casa, memory.bruno)));
    store.fails = error.AlreadyExists;
    try equalText("access.invitation.gone", key(try use_case.answer(@splat(3), true)));
}

test "renaming and removing a ledger check the name first" {
    var store: memory.MemoryAccess = .{};
    const use_case: AccessUseCase = .{ .directory = store.directory() };

    try equalText("access.ledger.name.required", key(try use_case.rename(memory.casa, "")));
    try expect(try use_case.rename(memory.casa, "Lar") == null);
    try equalText("access.ledger.confirm", key(try use_case.removeLedger(memory.casa, "Casa", "Lar")));
    try expect(try use_case.removeLedger(memory.casa, "Casa", "Casa") == null);
    store.fails = error.Denied;
    try equalText("access.denied", key(try use_case.rename(memory.casa, "Lar")));
    try equalText("access.denied", key(try use_case.removeLedger(memory.casa, "Casa", "Casa")));
    try equal(@as(u32, 2), store.writes);
}

test "in the server, what touches a ledger stays in the ledger and the role of the actor" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();
    var store: memory.MemoryAccess = .{};
    const other: [16]u8 = @splat(9);
    const reader: AccessUseCase = .{ .directory = store.directory(), .actor = .{ .user = memory.ana, .ledger = memory.casa, .role = .reader } };

    try expect((try reader.members(scratch, memory.casa)).len == 2);
    try std.testing.expectError(error.NotFound, reader.members(scratch, other));
    try std.testing.expectError(error.NotFound, reader.pending(scratch, memory.casa));
    try equalText("access.denied", key(try reader.invite(memory.casa, "ana", .reader)));
    try equalText("access.denied", key(try reader.revoke(@splat(5))));
    try equalText("access.denied", key(try reader.rename(memory.casa, "Lar")));
    try equalText("access.denied", key(try reader.removeLedger(memory.casa, "Casa", "Casa")));
    try equalText("access.denied", key(try reader.removeMember(memory.casa, memory.bruno)));
    try expect(try reader.removeMember(memory.casa, memory.ana) == null);
    try equal(@as(u32, 1), store.writes);

    const outside: AccessUseCase = .{ .directory = store.directory(), .actor = .{ .user = memory.ana } };
    try equalText("access.denied", key(try outside.revoke(@splat(5))));
    const owner: AccessUseCase = .{ .directory = store.directory(), .actor = .{ .user = memory.bruno, .ledger = memory.casa, .role = .owner } };
    try expect(try owner.revoke(@splat(5)) == null);
    try equalText("ana", (try owner.pending(scratch, memory.casa))[0].login);
}
