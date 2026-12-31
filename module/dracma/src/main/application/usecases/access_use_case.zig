//! Use cases of the access context: sign in and out, users, the ledgers of the user and who is in each. The forms are
//! checked by `application/access.zig`; who may do what is decided by the directory (the database), whose refusals come back here
//! as `Refusal`. An error of the storage goes up as it is. In the server, where the database does not know the user, the
//! use case is made for one request with its `Actor`, and checks it before anything that touches a ledger: what is done
//! is anchored in that user and that ledger.
const std = @import("std");
const Allocator = std.mem.Allocator;

const access = @import("application/access.zig");
const signup_code = @import("application/access.zig").signup_code;
const directories = @import("application/ports/access_directory.zig");
const AccessDirectory = directories.AccessDirectory;
const logger = @import("commons/logger.zig");
const Id = @import("domain/shared.zig").id.Id;
const refusals = @import("domain/shared.zig").refusal;
const Outcome = refusals.Outcome;
const Refusal = refusals.Refusal;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.application.usecases";

/// The keys of what the directory refuses, by what was asked.
const Keys = struct { not_found: []const u8, exists: []const u8 = "access.denied" };

/// A code just generated: as it is shown, for whom and how long it is good.
pub const IssuedCode = struct { code: [signup_code.len + 1]u8, login: access.Shown, lasts_ms: u64 };

/// The directory and who asks; it keeps nothing between two calls.
pub const AccessUseCase = struct {
    directory: AccessDirectory,
    /// Who asks, in the server; null where the database knows the user (standalone).
    actor: ?access.Actor = null,
    /// Criar usuário asks for the one-use code of the CPF (server).
    code_required: bool = false,

    /// Null when the actor (if any) may do `need` in `ledger`.
    fn anchored(self: AccessUseCase, ledger: Id, need: access.Need) ?Refusal {
        const actor = self.actor orelse return null;
        return actor.check(ledger, need);
    }

    /// For a list: an actor that may not read `ledger` is not found.
    fn readable(self: AccessUseCase, ledger: Id, need: access.Need) error{NotFound}!void {
        if (self.anchored(ledger, need) != null) return error.NotFound;
    }

    /// The CPF, by its digits (in `out`), whose password Entrar has to check; or the refusal that needs no password: a form
    /// not filled, or what is no CPF.
    pub fn signingIn(out: *[access.cpf_len]u8, login: []const u8, password: []const u8) Outcome([]const u8) {
        if (access.checkSignIn(login, password)) |refused| return .{ .refused = refused };
        const cpf = access.signInText(out, login) orelse return .{ .refused = Refusal.rule("access.sign_in.refused") };
        return .{ .done = cpf };
    }

    /// Entrar, for every interface: the session of the user, if the CPF and the password match (`authenticate`). The log
    /// says who signed in, and that a password was refused; a form not filled, or what is no CPF, is not said.
    pub fn signIn(self: AccessUseCase, login: []const u8, password: []const u8) !Outcome(access.User) {
        var digits: [access.cpf_len]u8 = undefined;
        switch (signingIn(&digits, login, password)) {
            .done => {},
            .refused => |refused| return .{ .refused = refused },
        }
        const outcome = try self.authenticate(login, password);
        switch (outcome) {
            .done => |user| logger.info(module_name, "usuário autenticado {s}", .{user.shown.text()}),
            .refused => logger.info(module_name, "sign in refused", .{}),
        }
        return outcome;
    }

    /// The user, if the CPF (with its dots and dash or without them) and the password match, with its CPF as the screens
    /// show it. By itself, for who is already in and types the password again (the administrator mode): it is no sign in.
    pub fn authenticate(self: AccessUseCase, login: []const u8, password: []const u8) !Outcome(access.User) {
        var digits: [access.cpf_len]u8 = undefined;
        const cpf = switch (signingIn(&digits, login, password)) {
            .done => |cpf| cpf,
            .refused => |refused| return .{ .refused = refused },
        };
        const credentials: directories.Credentials = .{ .login = cpf, .password = password };
        var user = try self.directory.signIn(credentials) orelse return .{ .refused = Refusal.rule("access.sign_in.refused") };
        user.shown = access.shownCpf(user.login);
        return .{ .done = user };
    }

    pub fn signOut(self: AccessUseCase) void {
        self.directory.signOut();
        logger.debug(module_name, "signed out", .{});
    }

    pub fn createUser(self: AccessUseCase, user: access.NewUser) !?Refusal {
        var digits: [access.cpf_len]u8 = undefined;
        const cpf = access.validCpfText(&digits, user.login) orelse return Refusal.validation("access.login.invalid");
        if (access.checkNewUser(user)) |refused| return refused;
        var spec: directories.NewUser = .{ .login = cpf, .name = access.trimmed(user.name), .password = user.password };
        var hash: signup_code.Hash = undefined;
        if (self.code_required) {
            if (access.trimmed(user.code).len == 0) return Refusal.validation("access.code.required");
            const code = signup_code.typed(user.code) orelse return Refusal.validation("access.code.invalid");
            hash = signup_code.hash(code);
            spec.code = &hash;
        }
        const keys: Keys = .{ .not_found = "access.denied", .exists = "access.user.exists" };
        return settled(self.directory.createUser(spec), keys, "user created");
    }

    /// A new code for the CPF typed, in place of the one it had: drawn from the secure source of `io`, kept by its hash
    /// and shown only now. For an administrator, whom the caller has checked.
    pub fn issueCode(self: AccessUseCase, io: std.Io, login: []const u8) !Outcome(IssuedCode) {
        var digits: [access.cpf_len]u8 = undefined;
        const cpf = access.validCpfText(&digits, login) orelse return .{ .refused = Refusal.validation("access.login.invalid") };
        const source: std.Random.IoSource = .{ .io = io };
        const code = signup_code.made(source.interface());
        const hash = signup_code.hash(code);
        try self.directory.keepCode(.{ .login = cpf, .hash = &hash, .lasts_ms = signup_code.lasts_ms });
        return .{ .done = .{ .code = signup_code.shown(code), .login = access.shownCpf(cpf), .lasts_ms = signup_code.lasts_ms } };
    }

    /// Keeps the pause typed between two reloads (F5) of a session: the seconds, or why not. For an administrator, whom
    /// the caller has checked.
    pub fn keepReloadPause(self: AccessUseCase, text: []const u8) !Outcome(u32) {
        const reload = @import("application/access.zig").reload;
        const typed = reload.typed(text);
        if (typed == .done) {
            try self.directory.keepReloadPause(typed.done);
            logger.info(module_name, "pause between reloads changed to {d} s", .{typed.done});
        }
        return typed;
    }

    pub fn ledgers(self: AccessUseCase, scratch: Allocator) ![]const access.Ledger {
        return self.directory.ledgers(scratch);
    }

    pub fn invitations(self: AccessUseCase, scratch: Allocator) ![]const access.Invitation {
        return self.directory.invitations(scratch);
    }

    /// A new ledger of the user, named as none of its others.
    pub fn createLedger(self: AccessUseCase, scratch: Allocator, name: []const u8) !?Refusal {
        const owned = try self.directory.ledgers(scratch);
        const taken = try scratch.alloc([]const u8, owned.len);
        for (taken, owned) |*slot, ledger| slot.* = ledger.name;
        if (access.checkLedgerName(name, taken)) |refused| return refused;
        _ = self.directory.createLedger(access.trimmed(name)) catch |err| return refusal(err, .{ .not_found = "access.denied" });
        logger.info(module_name, "ledger created", .{});
        return null;
    }

    pub fn answer(self: AccessUseCase, invitation: Id, accept: bool) !?Refusal {
        const keys: Keys = .{ .not_found = "access.invitation.gone", .exists = "access.invitation.gone" };
        return settled(self.directory.answer(invitation, accept), keys, "invitation answered");
    }

    /// The members, each CPF as the screens show it: whole for the user of the session, masked for the others.
    pub fn members(self: AccessUseCase, scratch: Allocator, ledger: Id) ![]const access.Member {
        try self.readable(ledger, .read);
        const found = try self.directory.members(scratch, ledger);
        const shown = try scratch.dupe(access.Member, found);
        for (shown) |*member| {
            const cpf = if (member.me) access.shownCpf(member.login) else access.maskedCpf(member.login);
            member.login = try scratch.dupe(u8, cpf.text());
        }
        return shown;
    }

    /// The invitations not answered yet, each CPF masked.
    pub fn pending(self: AccessUseCase, scratch: Allocator, ledger: Id) ![]const access.Pending {
        try self.readable(ledger, .manage);
        const found = try self.directory.pending(scratch, ledger);
        const shown = try scratch.dupe(access.Pending, found);
        for (shown) |*invitation| {
            const cpf = access.maskedCpf(invitation.login);
            invitation.login = try scratch.dupe(u8, cpf.text());
        }
        return shown;
    }

    pub fn invite(self: AccessUseCase, ledger: Id, login: []const u8, role: ?access.Role) !?Refusal {
        if (self.anchored(ledger, .manage)) |refused| return refused;
        const chosen = role orelse return Refusal.validation("access.invite.role");
        if (access.checkInvite(login, chosen)) |refused| return refused;
        var digits: [access.cpf_len]u8 = undefined;
        const cpf = access.validCpfText(&digits, login) orelse return Refusal.validation("access.login.invalid");
        const spec: directories.Invite = .{ .ledger = ledger, .login = cpf, .role = chosen };
        const keys: Keys = .{ .not_found = "access.invite.no_user", .exists = "access.invite.exists" };
        return settled(self.directory.invite(spec), keys, "user invited");
    }

    /// In the server, only in the ledger of the actor, which owns it.
    pub fn revoke(self: AccessUseCase, invitation: Id) !?Refusal {
        if (self.actor) |actor| {
            if (actor.check(actor.ledger orelse return Refusal.notFound("access.denied"), .manage)) |refused| return refused;
        }
        return settled(self.directory.revoke(invitation), .{ .not_found = "access.invitation.gone" }, "invitation revoked");
    }

    /// Takes `user` out of `ledger`; the user of the session itself leaves.
    pub fn removeMember(self: AccessUseCase, ledger: Id, user: Id) !?Refusal {
        const leaving = if (self.actor) |actor| std.mem.eql(u8, &actor.user, &user) else true;
        if (self.anchored(ledger, if (leaving) .read else .manage)) |refused| return refused;
        return settled(self.directory.removeMember(ledger, user), .{ .not_found = "access.member.gone" }, "member removed");
    }

    /// Another name for the ledger, which none of the others of the user has.
    pub fn rename(self: AccessUseCase, scratch: Allocator, ledger: Id, name: []const u8) !?Refusal {
        if (self.anchored(ledger, .write)) |refused| return refused;
        var taken: std.ArrayList([]const u8) = .empty;
        for (try self.directory.ledgers(scratch)) |each| {
            if (!std.mem.eql(u8, &each.id, &ledger)) try taken.append(scratch, each.name);
        }
        if (access.checkLedgerName(name, taken.items)) |refused| return refused;
        return settled(self.directory.rename(ledger, access.trimmed(name)), .{ .not_found = "access.denied" }, "ledger renamed");
    }

    /// The data of the Java dracma, on the first sign in to this database, as a ledger of the user of the session: true
    /// when this one brought them.
    pub fn importLegacy(self: AccessUseCase) !bool {
        const brought = try self.directory.importLegacy(access.legacy_ledger);
        if (brought) logger.info(module_name, "data of the Java imported", .{});
        return brought;
    }

    /// Removes the ledger once its name, as the directory has it now, is typed again.
    pub fn removeLedger(self: AccessUseCase, scratch: Allocator, ledger: Id, typed: []const u8) !?Refusal {
        if (self.anchored(ledger, .manage)) |refused| return refused;
        const name = for (try self.directory.ledgers(scratch)) |each| {
            if (std.mem.eql(u8, &each.id, &ledger)) break each.name;
        } else return Refusal.notFound("access.denied");
        if (access.checkRemoval(name, typed)) |refused| return refused;
        return settled(self.directory.removeLedger(ledger), .{ .not_found = "access.denied" }, "ledger removed");
    }
};

/// What the directory answered: nothing, and then the log says what was `done`; a refusal, or the error of the storage.
fn settled(answer: anyerror!void, keys: Keys, comptime done: []const u8) !?Refusal {
    answer catch |err| return refusal(err, keys);
    logger.info(module_name, done, .{});
    return null;
}

fn refusal(err: anyerror, keys: Keys) !?Refusal {
    return switch (err) {
        error.NotFound => Refusal.notFound(keys.not_found),
        error.AlreadyExists => Refusal.rule(keys.exists),
        error.Denied => Refusal.rule("access.denied"),
        error.BadCode => Refusal.rule("access.code.invalid"),
        else => err,
    };
}
