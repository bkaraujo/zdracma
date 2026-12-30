//! The facade of the screens of access in the client mode: each call goes to the routes of access of the server
//! (`infrastructure/http/server/access_routes.zig`), where the use case runs. The screens show what the server refused;
//! a server that cannot be reached is refused as `server.unreachable` (Entrar then shows its warning), anything else that
//! fails as `server.failed`. A list that cannot be read is an error. There is no data of the Java to import here.
const std = @import("std");
const Allocator = std.mem.Allocator;

const facades = @import("application/ports/access_facade.zig");
const logger = @import("commons/logger.zig");
const access = @import("domain/access/access.zig");
const Named = @import("domain/preferences/settings.zig").Named;
const Id = @import("domain/shared/id.zig").Id;
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const remotes = @import("infrastructure/http/client/remote.zig");
const Remote = remotes.Remote;
const wire = @import("infrastructure/http/wire/access_wire.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.http.client";

/// Owns the login and the name of the user, not `remote`.
pub const RemoteAccessFacade = struct {
    remote: *Remote,
    /// The user of the open session, as the screens keep it.
    login: std.ArrayList(u8) = .empty,
    name: std.ArrayList(u8) = .empty,

    pub fn deinit(self: *RemoteAccessFacade) void {
        self.login.deinit(self.remote.gpa);
        self.name.deinit(self.remote.gpa);
    }

    /// Valid while `self` is.
    pub fn facade(self: *RemoteAccessFacade) facades.AccessFacade {
        return .{
            .context = self,
            .code_required = true,
            .claim_fn = claim,
            .sign_in_fn = signIn,
            .sign_out_fn = signOut,
            .create_user_fn = createUser,
            .ledgers_fn = ledgers,
            .invitations_fn = invitations,
            .create_ledger_fn = createLedger,
            .answer_fn = answer,
            .members_fn = members,
            .pending_fn = pending,
            .invite_fn = invite,
            .revoke_fn = revoke,
            .remove_member_fn = removeMember,
            .rename_fn = rename,
            .remove_ledger_fn = removeLedger,
            .import_legacy_fn = importLegacy,
            .settings = .{ .context = self, .load_fn = settings, .keep_fn = keepSettings },
            .reload_fn = reload,
        };
    }

    fn of(context: *anyopaque) *RemoteAccessFacade {
        return @ptrCast(@alignCast(context));
    }

    /// The server answers: any reply, even a refusal, says it is there.
    fn claim(context: *anyopaque) facades.Reach {
        var arena = std.heap.ArenaAllocator.init(of(context).remote.gpa);
        defer arena.deinit();
        const remote = of(context).remote;
        _ = remote.transport.send(arena.allocator(), .{ .method = .get, .path = "/" }) catch |err| return switch (err) {
            error.Unreachable => .offline,
            else => .ready,
        };
        return .ready;
    }

    fn signIn(context: *anyopaque, login: []const u8, password: []const u8) facades.SignedIn {
        const self = of(context);
        var arena = std.heap.ArenaAllocator.init(self.remote.gpa);
        defer arena.deinit();
        const body: wire.Credentials = .{ .login = login, .password = password };
        const outcome = self.remote.call(wire.Session, arena.allocator(), .post, "/api/v1/sessions", body) catch |err|
            return .{ .refused = refusalOf(err) };
        const session = switch (outcome) {
            .done => |session| session,
            .refused => |refused| return .{ .refused = refused.refusal },
        };
        self.keep(session) catch |err| return .{ .refused = refusalOf(err) };
        const shown: access.Shown = .of(self.login.items);
        return .{ .done = .{ .login = self.login.items, .name = self.name.items, .admin = session.admin, .shown = shown } };
    }

    fn keep(self: *RemoteAccessFacade, session: wire.Session) Allocator.Error!void {
        const gpa = self.remote.gpa;
        self.login.clearRetainingCapacity();
        self.name.clearRetainingCapacity();
        try self.login.appendSlice(gpa, session.login);
        try self.name.appendSlice(gpa, session.name);
        try self.remote.keep(session.token);
    }

    /// Sair: the session ends on the server too; this side forgets it whatever the server says.
    fn signOut(context: *anyopaque) void {
        const self = of(context);
        var arena = std.heap.ArenaAllocator.init(self.remote.gpa);
        defer arena.deinit();
        _ = self.remote.call(void, arena.allocator(), .delete, "/api/v1/sessions", null) catch |err| {
            logger.warn(module_name, "session not closed on the server: {t}", .{err});
        };
        self.remote.forget();
    }

    fn createUser(context: *anyopaque, user: access.NewUser) ?Refusal {
        const body: wire.NewUser = .{ .login = user.login, .name = user.name, .password = user.password, .repeat = user.repeat, .code = user.code };
        return of(context).write(.post, "/api/v1/users", body);
    }

    fn ledgers(context: *anyopaque, scratch: Allocator) anyerror![]const access.Ledger {
        const list = try of(context).read(wire.Ledgers, scratch, "/api/v1/ledgers");
        return converted(access.Ledger, scratch, list.items, wire.ledgerFrom);
    }

    fn invitations(context: *anyopaque, scratch: Allocator) anyerror![]const access.Invitation {
        const list = try of(context).read(wire.Invitations, scratch, "/api/v1/invitations");
        return converted(access.Invitation, scratch, list.items, wire.invitationFrom);
    }

    fn createLedger(context: *anyopaque, _: Allocator, name: []const u8) ?Refusal {
        return of(context).write(.post, "/api/v1/ledgers", wire.Name{ .name = name });
    }

    fn answer(context: *anyopaque, invitation: Id, accept: bool) ?Refusal {
        return of(context).writeAt(.post, "/invitations/{s}", invitation, wire.Answer{ .accept = accept });
    }

    fn members(context: *anyopaque, scratch: Allocator, ledger: Id) anyerror![]const access.Member {
        const list = try of(context).read(wire.Members, scratch, try remotes.route(scratch, "/ledgers/{s}/members", ledger));
        return converted(access.Member, scratch, list.items, wire.memberFrom);
    }

    fn pending(context: *anyopaque, scratch: Allocator, ledger: Id) anyerror![]const access.Pending {
        const list = try of(context).read(wire.Pendings, scratch, try remotes.route(scratch, "/ledgers/{s}/invitations", ledger));
        return converted(access.Pending, scratch, list.items, wire.pendingFrom);
    }

    fn invite(context: *anyopaque, ledger: Id, login: []const u8, role: ?access.Role) ?Refusal {
        const body: wire.Invite = .{ .login = login, .role = if (role) |given| .of(given) else .none };
        return of(context).writeAt(.post, "/ledgers/{s}/invitations", ledger, body);
    }

    fn revoke(context: *anyopaque, ledger: Id, invitation: Id) ?Refusal {
        const self = of(context);
        var arena = std.heap.ArenaAllocator.init(self.remote.gpa);
        defer arena.deinit();
        const path = remotes.route2(arena.allocator(), "/ledgers/{s}/invitations/{s}", ledger, invitation) catch |err| return refusalOf(err);
        return self.writeIn(arena.allocator(), .delete, path, null);
    }

    fn removeMember(context: *anyopaque, ledger: Id, user: Id) ?Refusal {
        const self = of(context);
        var arena = std.heap.ArenaAllocator.init(self.remote.gpa);
        defer arena.deinit();
        const path = remotes.route2(arena.allocator(), "/ledgers/{s}/members/{s}", ledger, user) catch |err| return refusalOf(err);
        return self.writeIn(arena.allocator(), .delete, path, null);
    }

    fn rename(context: *anyopaque, ledger: Id, name: []const u8) ?Refusal {
        return of(context).writeAt(.patch, "/ledgers/{s}", ledger, wire.Name{ .name = name });
    }

    fn removeLedger(context: *anyopaque, ledger: Id, removal: facades.Removal) ?Refusal {
        return of(context).writeAt(.delete, "/ledgers/{s}", ledger, wire.Removal{ .name = removal.name, .typed = removal.typed });
    }

    fn importLegacy(_: *anyopaque) bool {
        return false;
    }

    fn reload(context: *anyopaque) ?Refusal {
        return of(context).write(.post, "/api/v1/reloads", null);
    }

    fn settings(context: *anyopaque, scratch: Allocator) anyerror![]const Named {
        const list = try of(context).read(wire.Settings, scratch, "/api/v1/settings");
        return wire.settingsFrom(scratch, list);
    }

    fn keepSettings(context: *anyopaque, given: []const Named) ?Refusal {
        const self = of(context);
        var arena = std.heap.ArenaAllocator.init(self.remote.gpa);
        defer arena.deinit();
        const body = wire.settingsOf(arena.allocator(), given) catch |err| return refusalOf(err);
        return self.writeIn(arena.allocator(), .post, "/api/v1/settings", body);
    }

    /// A write: null when the server took it, else why not.
    fn write(self: *RemoteAccessFacade, method: Method, path: []const u8, body: anytype) ?Refusal {
        var arena = std.heap.ArenaAllocator.init(self.remote.gpa);
        defer arena.deinit();
        return self.writeIn(arena.allocator(), method, path, body);
    }

    /// `write` to a path with an id.
    fn writeAt(self: *RemoteAccessFacade, method: Method, comptime rest: []const u8, id: Id, body: anytype) ?Refusal {
        var arena = std.heap.ArenaAllocator.init(self.remote.gpa);
        defer arena.deinit();
        const path = remotes.route(arena.allocator(), rest, id) catch |err| return refusalOf(err);
        return self.writeIn(arena.allocator(), method, path, body);
    }

    fn writeIn(self: *RemoteAccessFacade, arena: Allocator, method: Method, path: []const u8, body: anytype) ?Refusal {
        const outcome = self.remote.call(void, arena, method, path, body) catch |err| return refusalOf(err);
        return switch (outcome) {
            .done => null,
            .refused => |refused| refused.refusal,
        };
    }

    /// A list; a refusal is an error, as a list that cannot be read is.
    fn read(self: *RemoteAccessFacade, comptime T: type, scratch: Allocator, path: []const u8) !T {
        return switch (try self.remote.call(T, scratch, .get, path, null)) {
            .done => |list| list,
            .refused => |refused| {
                logger.warn(module_name, "list refused: {s}", .{refused.refusal.key});
                return error.Refused;
            },
        };
    }
};

const Method = @import("commons/protocol/http/method.zig").Method;

/// The items of the server as the screens take them; one they cannot take fails the list.
fn converted(comptime T: type, scratch: Allocator, items: anytype, comptime convert: anytype) ![]const T {
    const out = try scratch.alloc(T, items.len);
    for (out, items) |*slot, item| slot.* = try convert(item);
    return out;
}

/// What the screens say for a call that did not reach a reply.
fn refusalOf(err: (remotes.Error || Allocator.Error)) Refusal {
    return switch (err) {
        error.Unreachable => remotes.unreachable_refusal,
        error.Failed, error.OutOfMemory => remotes.failed_refusal,
    };
}
