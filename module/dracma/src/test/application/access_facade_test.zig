const std = @import("std");
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const strings = std.testing.expectEqualStrings;

fn key(refused: anytype) []const u8 {
    return if (refused) |found| found.key else "";
}

test "the local facade keeps the preferences of the user all together, and leaves out what the rule does not take" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const memory = @import("memory_access.zig");
    var store: memory.MemoryAccess = .{};
    const locals = @import("infrastructure/ui/screens/facade/local/local_access_facade.zig");
    var local: locals.LocalAccessFacade = .{ .use_case = .{ .directory = store.directory() } };
    const settings = local.facade().settings;

    try expect((try settings.load(arena.allocator())).len == 0);
    try expect(settings.keep(&.{ .{ .name = "THEME", .value = "dark" }, .{ .name = "FONT_SIDE", .value = "16" } }) == null);
    try strings("settings.TOAST_LIMIT.range", key(settings.keep(&.{ .{ .name = "THEME", .value = "light" }, .{ .name = "TOAST_LIMIT", .value = "6" } })));
    try strings("dark", store.preference("THEME"));
    store.prefer("LANGUAGE", "pt_BR");
    const found = try settings.load(arena.allocator());
    try expect(found.len == 2);
    try strings("16", found[1].value);

    store.fails = error.NoDatabase;
    try strings("storage.unavailable", key(settings.keep(&.{.{ .name = "THEME", .value = "light" }})));
    store.fail_preferences = error.NoDatabase;
    try std.testing.expectError(error.NoDatabase, settings.load(arena.allocator()));
}

test "the local facade answers by the use case, and says a storage that fails as unavailable" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();

    const memory = @import("memory_access.zig");
    var store: memory.MemoryAccess = .{};

    const locals = @import("infrastructure/ui/screens/facade/local/local_access_facade.zig");
    var local: locals.LocalAccessFacade = .{ .use_case = .{ .directory = store.directory() } };
    const facade = local.facade();

    try expect(facade.claim() == .ready);
    try strings(memory.bruno_cpf, facade.signIn("529.982.247-25", "segredo123").done.login);
    try strings("Casa", (try facade.ledgers(scratch))[0].name);
    try strings("Ana", (try facade.invitations(scratch))[0].from);
    try strings("***.444.777-**", (try facade.members(scratch, memory.casa))[1].login);
    try strings("***.444.777-**", (try facade.pending(scratch, memory.casa))[0].login);
    facade.signOut();
    try expect(!store.signed);

    store.fails = error.NoDatabase;
    const unavailable = "storage.unavailable";
    try strings(unavailable, facade.signIn(memory.bruno_cpf, "segredo123").refused.key);
    try strings(unavailable, key(facade.createUser(.{ .login = memory.ana_cpf, .name = "Ana", .password = "segredo123", .repeat = "segredo123" })));
    try strings(unavailable, key(facade.createLedger(scratch, "Viagem")));
    try strings(unavailable, key(facade.answer(memory.casa, true)));
    try strings(unavailable, key(facade.invite(memory.casa, memory.ana_cpf, .reader)));
    try strings(unavailable, key(facade.revoke(memory.casa, memory.casa)));
    try strings(unavailable, key(facade.removeMember(memory.casa, memory.ana)));
    try strings(unavailable, key(facade.rename(memory.casa, "Lar")));
    try strings(unavailable, key(facade.removeLedger(memory.casa, .{ .name = "Casa", .typed = "Casa" })));
    try expect(!facade.importLegacy());
    // The database is another's now.
    store.fails = error.Unclaimed;
    try strings("storage.unclaimed", key(facade.rename(memory.casa, "Lar")));
    store.fails = error.Expired;
    try strings("access.session.expired", key(facade.rename(memory.casa, "Lar")));
    store.fails = null;
    store.legacy = true;
    try expect(facade.importLegacy());
    try expect(!facade.importLegacy());
}
