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
    try equalText("access.sign_in.refused", (try use_case.signIn("529.982.247-25", "errada")).refused.key);
    try equalText("access.sign_in.refused", (try use_case.signIn("bruno", "segredo123")).refused.key);
    try equalText("access.sign_in.refused", (try use_case.signIn("529.982.247-26", "segredo123")).refused.key);
    const signed = (try use_case.signIn(" 529.982.247-25 ", "segredo123")).done;
    try equalText("Bruno Araújo", signed.name);
    try equalText(memory.bruno_cpf, signed.login);
    try equalText("529.982.247-25", signed.shown.text());
    try expect(store.signed);
    use_case.signOut();
    try expect(!store.signed);
    store.fails = error.NoDatabase;
    try std.testing.expectError(error.NoDatabase, use_case.signIn(memory.bruno_cpf, "segredo123"));
}

test "signing in logs the CPF, at info; a wrong password, that it was refused; a password typed again, nothing" {
    const logger = @import("commons/logger.zig");
    const memory_channel = @import("commons/logger/memory_channel.zig");
    var sink = memory_channel.MemoryChannel.init(gpa);
    defer sink.deinit();
    logger.setChannel(sink.channel());
    defer logger.deinit();
    logger.setLevel(.info);

    var store: memory.MemoryAccess = .{};
    const use_case: AccessUseCase = .{ .directory = store.directory() };
    try expect(try use_case.authenticate(memory.bruno_cpf, "segredo123") == .done);
    try expect(try use_case.authenticate("bruno", "segredo123") == .refused);
    try expect(try use_case.signIn("bruno", "segredo123") == .refused);
    try equal(0, sink.count());
    try expect(try use_case.signIn(memory.bruno_cpf, "errada") == .refused);
    try expect(std.mem.endsWith(u8, sink.line(0), " - sign in refused"));
    try expect(try use_case.signIn(memory.bruno_cpf, "segredo123") == .done);
    try equal(2, sink.count());
    try expect(std.mem.endsWith(u8, sink.line(1), " - usuário autenticado 529.982.247-25"));
}

test "what is done of the users and the ledgers is said in the log once, and what is refused is not" {
    const logger = @import("commons/logger.zig");
    const memory_channel = @import("commons/logger/memory_channel.zig");
    var sink = memory_channel.MemoryChannel.init(gpa);
    defer sink.deinit();
    logger.setChannel(sink.channel());
    defer logger.deinit();
    logger.setLevel(.debug);
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();

    var store: memory.MemoryAccess = .{ .legacy = true };
    const use_case: AccessUseCase = .{ .directory = store.directory() };
    const ana: @import("domain/access/access.zig").NewUser = .{
        .login = memory.ana_cpf,
        .name = "Ana",
        .password = "segredo123",
        .repeat = "segredo123",
    };
    try equal(null, try use_case.createUser(ana));
    try equal(null, try use_case.createLedger(scratch, "Viagem"));
    try equal(null, try use_case.answer(memory.casa, true));
    try equal(null, try use_case.invite(memory.casa, memory.ana_cpf, .reader));
    try equal(null, try use_case.revoke(memory.casa));
    try equal(null, try use_case.removeMember(memory.casa, memory.ana));
    try equal(null, try use_case.rename(scratch, memory.casa, "Casa"));
    try expect(try use_case.importLegacy());
    try expect(!try use_case.importLegacy());
    try equal(null, try use_case.removeLedger(scratch, memory.casa, "Casa"));
    use_case.signOut();
    store.fails = error.AlreadyExists;
    try expect(try use_case.createUser(ana) != null);

    const said = [_][]const u8{
        "user created",   "ledger created", "invitation answered",       "user invited",   "invitation revoked",
        "member removed", "ledger renamed", "data of the Java imported", "ledger removed", "signed out",
    };
    try equal(said.len, sink.count());
    for (said, 0..) |one, index| try expect(std.mem.endsWith(u8, sink.line(index), one));
}

test "creating a user maps what the directory refuses" {
    var store: memory.MemoryAccess = .{};
    const use_case: AccessUseCase = .{ .directory = store.directory() };
    const user: @import("domain/access/access.zig").NewUser = .{ .login = "111.444.777-35", .name = "Ana", .password = "segredo123", .repeat = "segredo123" };

    try equalText("access.login.invalid", key(try use_case.createUser(.{ .login = "", .name = "", .password = "", .repeat = "" })));
    try equalText("access.login.invalid", key(try use_case.createUser(.{ .login = "111.444.777-36", .name = "Ana", .password = "", .repeat = "" })));
    try equalText("access.name.required", key(try use_case.createUser(.{ .login = memory.ana_cpf, .name = "", .password = "", .repeat = "" })));
    try expect(try use_case.createUser(user) == null);
    try equalText(memory.ana_cpf, &store.last_login);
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

test "the lists come from the directory with each CPF as the screens show it" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var store: memory.MemoryAccess = .{};
    const use_case: AccessUseCase = .{ .directory = store.directory() };
    const scratch = arena.allocator();

    try equalText("Casa", (try use_case.ledgers(scratch))[0].name);
    try equalText("Viagem", (try use_case.invitations(scratch))[0].ledger);
    const members = try use_case.members(scratch, memory.casa);
    try expect(members[0].me);
    try equalText("529.982.247-25", members[0].login);
    try equalText("***.444.777-**", members[1].login);
    try equalText("***.444.777-**", (try use_case.pending(scratch, memory.casa))[0].login);
}

test "invitations ask a role an invitation may give" {
    var store: memory.MemoryAccess = .{};
    const use_case: AccessUseCase = .{ .directory = store.directory() };

    try equalText("access.invite.role", key(try use_case.invite(memory.casa, memory.ana_cpf, null)));
    try equalText("access.invite.role", key(try use_case.invite(memory.casa, memory.ana_cpf, .owner)));
    try equalText("access.login.invalid", key(try use_case.invite(memory.casa, "ana", .reader)));
    try expect(try use_case.invite(memory.casa, " 111.444.777-35 ", .reader) == null);
    try equalText(memory.ana_cpf, &store.last_login);
    try equal(@import("domain/access/access.zig").Role.reader, store.last_role.?);
    store.fails = error.NotFound;
    try equalText("access.invite.no_user", key(try use_case.invite(memory.casa, memory.ana_cpf, .editor)));
    store.fails = error.AlreadyExists;
    try equalText("access.invite.exists", key(try use_case.invite(memory.casa, memory.ana_cpf, .editor)));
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
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var store: memory.MemoryAccess = .{};
    const use_case: AccessUseCase = .{ .directory = store.directory() };

    try equalText("access.ledger.name.required", key(try use_case.rename(arena.allocator(), memory.casa, "")));
    try expect(try use_case.rename(arena.allocator(), memory.casa, "Lar") == null);
    // Its own name again is no other's; the one of another ledger is taken.
    try expect(try use_case.rename(arena.allocator(), memory.casa, "Casa") == null);
    try equalText("access.ledger.name.taken", key(try use_case.rename(arena.allocator(), memory.casa, " reforma ")));
    // A ledger the user is not in has no name to type.
    try equalText("access.denied", key(try use_case.removeLedger(arena.allocator(), @splat(9), "Casa")));
    try equalText("access.ledger.confirm", key(try use_case.removeLedger(arena.allocator(), memory.casa, "Lar")));
    try expect(try use_case.removeLedger(arena.allocator(), memory.casa, "Casa") == null);
    store.fails = error.Denied;
    try equalText("access.denied", key(try use_case.rename(arena.allocator(), memory.casa, "Lar")));
    try equalText("access.denied", key(try use_case.removeLedger(arena.allocator(), memory.casa, "Casa")));
    try equal(@as(u32, 3), store.writes);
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
    try equalText("access.denied", key(try reader.invite(memory.casa, memory.ana_cpf, .reader)));
    try equalText("access.denied", key(try reader.revoke(@splat(5))));
    try equalText("access.denied", key(try reader.rename(scratch, memory.casa, "Lar")));
    try equalText("access.denied", key(try reader.removeLedger(scratch, memory.casa, "Casa")));
    try equalText("access.denied", key(try reader.removeMember(memory.casa, memory.bruno)));
    try expect(try reader.removeMember(memory.casa, memory.ana) == null);
    try equal(@as(u32, 1), store.writes);

    const outside: AccessUseCase = .{ .directory = store.directory(), .actor = .{ .user = memory.ana } };
    try equalText("access.denied", key(try outside.revoke(@splat(5))));
    const owner: AccessUseCase = .{ .directory = store.directory(), .actor = .{ .user = memory.bruno, .ledger = memory.casa, .role = .owner } };
    try expect(try owner.revoke(@splat(5)) == null);
    try equalText("***.444.777-**", (try owner.pending(scratch, memory.casa))[0].login);
}

test "where the code is asked, it is the one of that CPF, and only where one can be kept is one issued" {
    var store: memory.MemoryAccess = .{};
    var use_case: AccessUseCase = .{ .directory = store.directory(), .code_required = true };
    var user: @import("domain/access/access.zig").NewUser = .{ .login = memory.ana_cpf, .name = "Ana", .password = "segredo123", .repeat = "segredo123" };
    try equalText("access.code.required", key(try use_case.createUser(user)));
    const issued = (try use_case.issueCode(std.testing.io, "111.444.777-35")).done;
    try equalText("111.444.777-35", issued.login.text());
    try equalText("access.login.invalid", (try use_case.issueCode(std.testing.io, "x")).refused.key);
    user.code = "AAAA-AAAA";
    try equalText("access.code.invalid", key(try use_case.createUser(user)));
    user.code = &issued.code;
    try expect(try use_case.createUser(user) == null);

    use_case.directory.keep_code_fn = null;
    try std.testing.expectError(error.Denied, use_case.issueCode(std.testing.io, memory.ana_cpf));
}

test "the pause between reloads typed is kept when it is one, and only where one can be kept" {
    var store: memory.MemoryAccess = .{};
    var use_case: AccessUseCase = .{ .directory = store.directory() };
    try equal(@as(u32, 9), (try use_case.keepReloadPause("9")).done);
    try equal(@as(?u32, 9), store.reload_pause_s);
    try equalText("admin.reload.pause.invalid", (try use_case.keepReloadPause("0")).refused.key);
    try equal(@as(?u32, 9), store.reload_pause_s);
    use_case.directory.keep_reload_pause_fn = null;
    try std.testing.expectError(error.Denied, use_case.keepReloadPause("9"));
}
