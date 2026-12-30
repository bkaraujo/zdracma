//! The adapters of the client mode over the routes of the server, as the server answers them (`api.zig`), through a
//! transport that can also be down, fail, or answer what the test says.
const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const memory = @import("../../application/memory_access.zig");
const apis = @import("api.zig");
const calls = @import("commons/protocol/http/call.zig");
const Status = @import("commons/protocol/http/status.zig").Status;
const remotes = @import("infrastructure/http/client/remote.zig");
const RemoteAccessFacade = @import("infrastructure/http/client/remote_access_facade.zig").RemoteAccessFacade;
const RemoteLedgerStore = @import("infrastructure/http/client/remote_ledger_store.zig").RemoteLedgerStore;
const access_wire = @import("infrastructure/http/wire/access_wire.zig");

/// The routes of the server as the transport, or what the test sets instead.
const Loop = struct {
    api: *apis.Api,
    down: bool = false,
    fail: bool = false,
    /// Answered in place of the routes.
    canned: ?calls.Reply = null,
    /// The path of the last call that reached the server.
    seen: []const u8 = "",

    fn transport(self: *Loop) remotes.Transport {
        return .{ .context = self, .send_fn = send };
    }

    fn send(context: *anyopaque, arena: std.mem.Allocator, call: calls.Call) remotes.Error!calls.Reply {
        const self: *Loop = @ptrCast(@alignCast(context));
        if (self.down) return error.Unreachable;
        if (self.fail) return error.Failed;
        self.seen = self.api.allocator().dupe(u8, call.path) catch return error.OutOfMemory;
        if (self.canned) |reply| return reply;
        var token: ?[]const u8 = null;
        for (call.headers) |field| {
            if (std.mem.eql(u8, field.name, "authorization")) token = field.value["Bearer ".len..];
        }
        const response = self.api.callIn(arena, call.method, call.path, token, call.body) catch return error.Failed;
        return .{ .status = response.status, .body = response.body.bytes };
    }
};

/// The adapters over one server in memory.
const Setup = struct {
    api: apis.Api,
    loop: Loop,
    remote: remotes.Remote,
    access: RemoteAccessFacade,
    store: RemoteLedgerStore,

    fn init(self: *Setup) !void {
        try self.api.init();
        self.loop = .{ .api = &self.api };
        self.remote = .{ .gpa = gpa, .transport = self.loop.transport() };
        self.access = .{ .remote = &self.remote };
        self.store = .{ .remote = &self.remote };
    }

    fn deinit(self: *Setup) void {
        self.store.deinit();
        self.access.deinit();
        self.remote.deinit();
        self.api.deinit();
    }

    /// The body of a reply the test answers.
    fn answer(self: *Setup, status: Status, value: anytype) !void {
        self.loop.canned = .{ .status = status, .body = try apis.encode(self.api.allocator(), value) };
    }
};

fn key(refused: anytype) []const u8 {
    return if (refused) |found| found.key else "";
}

test "Entrar, the lists and Sair go to the server, with the token of the session" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const facade = setup.access.facade();
    const scratch = setup.api.allocator();

    try equal(.ready, facade.claim());
    try equalText("access.sign_in.refused", facade.signIn("529.982.247-25", "errada12").refused.key);
    const user = facade.signIn(" 52998224725 ", "segredo123").done;
    try equalText("Bruno Araújo", user.name);
    try equalText("529.982.247-25", user.shown.text());
    try expect(setup.remote.token.items.len > 0);
    try equalText("Casa", (try facade.ledgers(scratch))[0].name);
    try equalText("Ana", (try facade.invitations(scratch))[0].from);
    try equalText("***.444.777-**", (try facade.members(scratch, memory.casa))[1].login);
    try equalText("***.444.777-**", (try facade.pending(scratch, memory.casa))[0].login);
    try expect(!facade.importLegacy());

    facade.signOut();
    try equal(@as(usize, 0), setup.remote.token.items.len);
    try std.testing.expectError(error.Refused, facade.ledgers(scratch));
    try equalText("access.session.expired", key(facade.createLedger(scratch, "Viagem")));
}

test "the writes of access go to their routes, and what the server refuses is said" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const facade = setup.access.facade();
    const scratch = setup.api.allocator();
    _ = facade.signIn("529.982.247-25", "segredo123").done;

    try expect(facade.code_required);
    setup.api.codeFor("39053344705");
    const Api = @import("api.zig").Api;
    try expect(facade.createUser(.{ .login = "390.533.447-05", .name = "Ana", .password = "segredo123", .repeat = "segredo123", .code = Api.code }) == null);
    try equalText("access.password.short", key(facade.createUser(.{ .login = "390.533.447-05", .name = "Ana", .password = "1", .repeat = "1" })));
    try expect(facade.createLedger(scratch, "Viagem") == null);
    try expect(facade.answer(memory.casa, true) == null);
    try expect(facade.invite(memory.casa, "111.444.777-35", .reader) == null);
    try expect(facade.invite(memory.casa, "111.444.777-35", null) != null);
    try expect(facade.revoke(memory.casa, @splat(5)) == null);
    try expect(std.mem.find(u8, setup.loop.seen, "/ledgers/") != null and std.mem.find(u8, setup.loop.seen, "/invitations/") != null);
    try expect(facade.removeMember(memory.casa, memory.ana) == null);
    try expect(facade.rename(memory.casa, "Lar") == null);
    try expect(facade.removeLedger(memory.casa, .{ .name = "Casa", .typed = "Lar" }) == null);
    try equalText("access.ledger.confirm", key(facade.removeLedger(memory.casa, .{ .name = "Casa", .typed = "Casa" })));
    // A ledger the user is not in: the guard answers 404 with no body.
    try equalText("access.ledger.gone", key(facade.rename(@splat(9), "Lar")));
    try std.testing.expectError(error.Refused, facade.members(scratch, @splat(9)));
}

test "the preferences of the user are read and kept on the server" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const facade = setup.access.facade();
    const scratch = setup.api.allocator();
    try equalText("access.session.expired", key(facade.settings.keep(&.{.{ .name = "THEME", .value = "dark" }})));
    _ = facade.signIn("529.982.247-25", "segredo123").done;
    try equal(@as(usize, 0), (try facade.settings.load(scratch)).len);
    try expect(facade.settings.keep(&.{ .{ .name = "THEME", .value = "dark" }, .{ .name = "FONT_SIDE", .value = "16" } }) == null);
    const found = try facade.settings.load(scratch);
    try equalText("THEME", found[0].name);
    try equalText("16", found[1].value);
    try equalText("settings.THEME.invalid", key(facade.settings.keep(&.{.{ .name = "THEME", .value = "blue" }})));
    setup.loop.down = true;
    try equalText("server.unreachable", key(facade.settings.keep(&.{.{ .name = "THEME", .value = "dark" }})));
    try std.testing.expectError(error.Unreachable, facade.settings.load(scratch));
    var tight = std.testing.FailingAllocator.init(gpa, .{ .fail_index = 0 });
    setup.remote.gpa = tight.allocator();
    try equalText("server.failed", key(facade.settings.keep(&.{.{ .name = "THEME", .value = "dark" }})));
    setup.remote.gpa = gpa;
}

test "a server that cannot be reached or fails is said so, and Entrar knows it is down" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const facade = setup.access.facade();
    const scratch = setup.api.allocator();

    setup.loop.down = true;
    try equal(.offline, facade.claim());
    try equalText("server.unreachable", facade.signIn("529.982.247-25", "segredo123").refused.key);
    try equalText("server.unreachable", key(facade.createLedger(scratch, "Viagem")));
    try std.testing.expectError(error.Unreachable, facade.ledgers(scratch));
    facade.signOut();
    setup.loop.down = false;
    setup.loop.fail = true;
    try equal(.ready, facade.claim());
    try equalText("server.failed", key(facade.rename(memory.casa, "Lar")));
    setup.loop.fail = false;

    // Answers this client cannot read.
    setup.loop.canned = .{ .status = .ok, .body = "\xff" };
    try std.testing.expectError(error.Failed, facade.ledgers(scratch));
    setup.loop.canned = .{ .status = .internal_server_error };
    try equalText("server.failed", key(facade.rename(memory.casa, "Lar")));
    setup.loop.canned = .{ .status = .not_modified };
    try equalText("server.failed", key(facade.rename(memory.casa, "Lar")));
    setup.loop.canned = .{ .status = .conflict, .body = "\xff" };
    try equalText("server.failed", key(facade.rename(memory.casa, "Lar")));
    setup.loop.canned = .{ .status = .forbidden };
    try equalText("access.denied", key(facade.rename(memory.casa, "Lar")));
    setup.loop.canned = .{ .status = .not_found };
    try equalText("access.ledger.gone", key(facade.rename(memory.casa, "Lar")));
    setup.loop.canned = .{ .status = .too_many_requests };
    try equalText("server.failed", key(facade.rename(memory.casa, "Lar")));
    try setup.answer(.ok, access_wire.Ledgers{ .items = &.{.{ .name = "Casa" }} });
    try std.testing.expectError(error.Invalid, facade.ledgers(scratch));
}

test "without memory to keep the session, Entrar says the server failed" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    // Each allocation in turn, so the one that keeps the session is among them whatever the call allocates before it.
    var fail: usize = 0;
    while (true) : (fail += 1) {
        var failing = std.testing.FailingAllocator.init(gpa, .{ .fail_index = fail });
        setup.remote.gpa = failing.allocator();
        switch (setup.access.facade().signIn("529.982.247-25", "segredo123")) {
            .done => break,
            .refused => |refused| try equalText("server.failed", refused.key),
        }
    }
    try expect(fail > 0);
    setup.remote.gpa = gpa;
    var tight = std.testing.FailingAllocator.init(gpa, .{ .fail_index = 0 });
    setup.remote.gpa = tight.allocator();
    try equalText("server.failed", key(setup.access.facade().revoke(memory.casa, memory.casa)));
    try equalText("server.failed", key(setup.access.facade().removeMember(memory.casa, memory.ana)));
    try equalText("server.failed", key(setup.access.facade().rename(memory.casa, "Lar")));
    setup.remote.gpa = gpa;
}

test "the ledger is read with its version, a change keeps on it, and one made on an older version is Changed" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    _ = setup.access.facade().signIn("529.982.247-25", "segredo123").done;
    const store = setup.store.store();

    var replica = try store.load(gpa, memory.casa);
    defer replica.deinit();
    try equal(@as(u64, 0), setup.store.versions.get(memory.casa).?);
    const group: @import("domain/replication/event.zig").Payload = .{ .group_saved = .{ .id = @splat(40), .name = "Casa" } };
    try store.persist(setup.api.allocator(), &replica, &.{group});
    try equal(@as(u64, 1), setup.store.versions.get(memory.casa).?);
    _ = setup.store.versions.remove(memory.casa);
    try std.testing.expectError(error.Changed, store.persist(setup.api.allocator(), &replica, &.{group}));
    var again = try store.load(gpa, memory.casa);
    defer again.deinit();
    try std.testing.expectError(error.Refused, store.persist(setup.api.allocator(), &again, &.{}));
    try std.testing.expectError(error.Refused, store.load(gpa, @splat(9)));
}

test "a reader cannot change the ledger, and a ledger that does not come whole is not opened" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const sessions = @import("infrastructure/http/server/sessions.zig");
    const opened = try setup.api.open.open(.of(memory.ana, .{ .login = "ana", .name = "Ana" }, sessions.nowMs(setup.api.open.io)));
    try setup.remote.keep(&opened);
    const store = setup.store.store();

    var replica = try store.load(gpa, memory.casa);
    defer replica.deinit();
    const group: @import("domain/replication/event.zig").Payload = .{ .group_saved = .{ .id = @splat(40), .name = "Casa" } };
    try std.testing.expectError(error.Denied, store.persist(setup.api.allocator(), &replica, &.{group}));

    const ledger_wire = @import("infrastructure/http/wire/ledger_wire.zig");
    try setup.answer(.ok, ledger_wire.State{});
    try std.testing.expectError(error.NoLedger, store.load(gpa, memory.casa));
    try setup.answer(.ok, ledger_wire.State{ .payloads = &.{.{}} });
    try std.testing.expectError(error.Invalid, store.load(gpa, memory.casa));
    setup.loop.down = true;
    try std.testing.expectError(error.Unreachable, store.load(gpa, memory.casa));
}

test "a second connection reads with the session and the versions of the first, which writes" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    var reader: remotes.Remote = .{ .gpa = gpa, .transport = setup.loop.transport(), .of = &setup.remote };
    defer reader.deinit();
    var reading: RemoteLedgerStore = .{ .remote = &reader, .of = &setup.store };
    defer reading.deinit();
    var lists: RemoteAccessFacade = .{ .remote = &reader };
    defer lists.deinit();
    _ = setup.access.facade().signIn("529.982.247-25", "segredo123").done;
    try equalText("Casa", (try lists.facade().ledgers(setup.api.allocator()))[0].name);

    var replica = try reading.store().load(gpa, memory.casa);
    defer replica.deinit();
    const group: @import("domain/replication/event.zig").Payload = .{ .group_saved = .{ .id = @splat(40), .name = "Casa" } };
    // Made on the version the other connection read.
    try setup.store.store().persist(setup.api.allocator(), &replica, &.{group});
    try equal(@as(u64, 1), setup.store.versions.get(memory.casa).?);
    try equal(@as(usize, 0), reading.versions.count());

    setup.access.facade().signOut();
    try std.testing.expectError(error.Refused, lists.facade().ledgers(setup.api.allocator()));
}

test "the token is written only when the connection that copies it lets go" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const Kept = struct {
        fn keep(remote: *remotes.Remote) void {
            remote.keep("abc") catch {};
        }
    };
    try expect(setup.remote.guard.tryLock());
    const other = try std.Thread.spawn(.{}, Kept.keep, .{&setup.remote});
    try std.testing.io.sleep(.fromMilliseconds(20), .awake);
    try equal(@as(usize, 0), setup.remote.token.items.len);
    setup.remote.guard.unlock();
    other.join();
    try equalText("abc", setup.remote.token.items);

    try expect(setup.store.guard.tryLock());
    const Read = struct {
        fn load(store: *RemoteLedgerStore) void {
            var replica = store.load(gpa, memory.casa) catch return;
            replica.deinit();
        }
    };
    _ = setup.access.facade().signIn("529.982.247-25", "segredo123").done;
    const loading = try std.Thread.spawn(.{}, Read.load, .{&setup.store});
    try std.testing.io.sleep(.fromMilliseconds(50), .awake);
    setup.store.guard.unlock();
    loading.join();
    try equal(@as(u64, 0), setup.store.versions.get(memory.casa).?);
}

test "pending invitations with a day out of range are refused" {
    try std.testing.expectError(error.Invalid, access_wire.pendingFrom(.{ .role = .reader, .sent = std.math.maxInt(i32) }));
    try std.testing.expectError(error.Invalid, access_wire.pendingFrom(.{ .role = .reader, .sent = std.math.minInt(i32) }));
    try std.testing.expectError(error.Invalid, access_wire.memberFrom(.{}));
    try std.testing.expectError(error.Invalid, access_wire.invitationFrom(.{}));
    try equal(@as(u8, 1), (try access_wire.pendingFrom(.{ .role = .owner, .sent = 0 })).sent.day);
}

test "the book reads the ledger again when someone else changed it, and says so" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    _ = setup.access.facade().signIn("529.982.247-25", "segredo123").done;
    const books = @import("infrastructure/ui/shell/book.zig");
    var book = try books.Book.attach(gpa, std.testing.io, setup.store.store(), memory.casa);
    defer book.close();
    const group: @import("domain/replication/event.zig").Payload = .{ .group_saved = .{ .id = @splat(40), .name = "Casa" } };
    try expect(try book.write(setup.api.allocator(), &.{group}) == null);
    // Someone else's change: the server is one version ahead of what this book read.
    _ = setup.store.versions.remove(memory.casa);
    const other: @import("domain/replication/event.zig").Payload = .{ .group_saved = .{ .id = @splat(41), .name = "Lar" } };
    try equalText("ledger.changed", key(try book.write(setup.api.allocator(), &.{other})));
    book.renew();
    try expect(book.ledger().projects.groups.contains(@splat(40)) and !book.ledger().projects.groups.contains(@splat(41)));
    try expect(try book.write(setup.api.allocator(), &.{other}) == null);

    // The server lost its claim on the database: nothing is written, and the book is read again.
    var held = false;
    setup.api.guard.claim = .{ .context = &held, .held_fn = @import("api.zig").Api.heldOf };
    const third: @import("domain/replication/event.zig").Payload = .{ .group_saved = .{ .id = @splat(42), .name = "Rua" } };
    try equalText("storage.unclaimed", key(try book.write(setup.api.allocator(), &.{third})));
    book.renew();
    held = true;
    try expect(try book.write(setup.api.allocator(), &.{third}) == null);

    // The session ended there: the window has to know.
    setup.remote.forget();
    try std.testing.expectError(error.Expired, setup.store.store().load(gpa, memory.casa));
    try equalText("access.session.expired", key(try book.write(setup.api.allocator(), &.{group})));
    try expect(book.expired);
}
