//! The port `AccessDirectory` over memory, for the tests: one ledger and one invitation, the password `segredo123`,
//! and the error each write answers.
const std = @import("std");
const Allocator = std.mem.Allocator;

const directories = @import("application/ports/access_directory.zig");
const access = @import("domain/access/access.zig");
const Named = @import("domain/preferences/settings.zig").Named;
const Id = @import("domain/shared/id.zig").Id;

pub const casa: Id = @splat(1);
pub const bruno: Id = @splat(2);
/// The CPFs of Bruno and of Ana, as the login is kept: 529.982.247-25 and 111.444.777-35.
pub const bruno_cpf = "52998224725";
pub const ana_cpf = "11144477735";
pub const ana: Id = @splat(6);

pub const MemoryAccess = struct {
    /// What every write answers; null is done.
    fails: ?anyerror = null,
    signed: bool = false,
    /// How many writes were done.
    writes: u32 = 0,
    /// The name of Casa, as `rename` left it.
    name: [access.ledger_name_max * 4]u8 = "Casa".* ++ @as([access.ledger_name_max * 4 - 4]u8, @splat(0)),
    name_len: usize = 4,
    last_role: ?access.Role = null,
    /// The CPF of the last user made or invited.
    last_login: [access.cpf_len]u8 = @splat(0),
    /// The lists cannot be read.
    fail_lists: bool = false,
    list_error: anyerror = error.NoDatabase,
    /// There are data of the Java not imported yet.
    legacy: bool = false,
    /// The hash and the CPF of the last code of Criar usuário kept; a user of the routes must give it.
    code_hash: [64]u8 = @splat(0),
    code_login: [access.cpf_len]u8 = @splat(0),
    /// The pause between reloads kept, in seconds.
    reload_pause_s: ?u32 = null,
    /// The preferences of the user, as the account keeps them: name and value, copied here.
    preferences: [8]Preference = @splat(.{}),
    /// The preferences cannot be read.
    fail_preferences: ?anyerror = null,

    const Preference = struct { name: [40]u8 = undefined, name_len: usize = 0, value: [200]u8 = undefined, value_len: usize = 0 };

    pub fn directory(self: *MemoryAccess) directories.AccessDirectory {
        return .{
            .context = self,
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
            .keep_code_fn = keepCode,
            .keep_reload_pause_fn = keepReloadPause,
        };
    }

    fn of(context: *anyopaque) *MemoryAccess {
        return @ptrCast(@alignCast(context));
    }

    fn write(context: *anyopaque) anyerror!void {
        const self = of(context);
        if (self.fails) |err| return err;
        self.writes += 1;
    }

    fn signIn(context: *anyopaque, credentials: directories.Credentials) anyerror!?access.User {
        const self = of(context);
        if (self.fails) |err| return err;
        self.signed = std.mem.eql(u8, credentials.login, bruno_cpf) and std.mem.eql(u8, credentials.password, "segredo123");
        return if (self.signed) .{ .login = bruno_cpf, .name = "Bruno Araújo" } else null;
    }

    fn signOut(context: *anyopaque) void {
        of(context).signed = false;
    }

    fn createUser(context: *anyopaque, user: directories.NewUser) anyerror!void {
        const self = of(context);
        if (user.code.len > 0 and !(std.mem.eql(u8, user.code, &self.code_hash) and std.mem.eql(u8, user.login, &self.code_login)))
            return error.BadCode;
        try write(context);
        keep(self, user.login);
    }

    fn keepCode(context: *anyopaque, code: directories.Code) anyerror!void {
        try write(context);
        const self = of(context);
        @memcpy(&self.code_hash, code.hash);
        @memcpy(&self.code_login, code.login);
    }

    fn keep(self: *MemoryAccess, login: []const u8) void {
        @memcpy(self.last_login[0..login.len], login);
    }

    fn keepReloadPause(context: *anyopaque, seconds: u32) anyerror!void {
        try write(context);
        of(context).reload_pause_s = seconds;
    }

    fn ledgers(context: *anyopaque, scratch: Allocator) anyerror![]const access.Ledger {
        if (of(context).fail_lists) return of(context).list_error;
        return scratch.dupe(access.Ledger, &.{
            .{ .id = casa, .name = of(context).name[0..of(context).name_len], .role = .owner, .members = 2 },
            .{ .id = @splat(7), .name = "Reforma", .role = .editor, .members = 1 },
        });
    }

    fn invitations(_: *anyopaque, scratch: Allocator) anyerror![]const access.Invitation {
        return scratch.dupe(access.Invitation, &.{.{ .id = @splat(3), .ledger = "Viagem", .from = "Ana", .role = .editor }});
    }

    fn createLedger(context: *anyopaque, _: []const u8) anyerror!Id {
        try write(context);
        return @splat(4);
    }

    fn answer(context: *anyopaque, _: Id, _: bool) anyerror!void {
        return write(context);
    }

    fn members(context: *anyopaque, scratch: Allocator, _: Id) anyerror![]const access.Member {
        if (of(context).fail_lists) return of(context).list_error;
        return scratch.dupe(access.Member, &.{
            .{ .user = bruno, .login = bruno_cpf, .name = "Bruno Araújo", .role = .owner, .me = true },
            .{ .user = ana, .login = ana_cpf, .name = "Ana Souza", .role = .editor, .me = false },
        });
    }

    fn pending(_: *anyopaque, scratch: Allocator, _: Id) anyerror![]const access.Pending {
        return scratch.dupe(access.Pending, &.{.{ .id = @splat(5), .login = ana_cpf, .role = .reader, .sent = .{ .year = 2026, .month = 12, .day = 19 } }});
    }

    fn invite(context: *anyopaque, spec: directories.Invite) anyerror!void {
        try write(context);
        of(context).last_role = spec.role;
        keep(of(context), spec.login);
    }

    fn revoke(context: *anyopaque, _: Id) anyerror!void {
        return write(context);
    }

    fn removeMember(context: *anyopaque, _: Id, _: Id) anyerror!void {
        return write(context);
    }

    fn rename(context: *anyopaque, ledger: Id, name: []const u8) anyerror!void {
        try write(context);
        if (!std.mem.eql(u8, &ledger, &casa)) return;
        const self = of(context);
        @memcpy(self.name[0..name.len], name);
        self.name_len = name.len;
    }

    fn removeLedger(context: *anyopaque, _: Id) anyerror!void {
        return write(context);
    }

    /// The value kept of the preference `name`; empty when there is none.
    pub fn preference(self: *const MemoryAccess, name: []const u8) []const u8 {
        for (&self.preferences) |*one| if (std.mem.eql(u8, one.name[0..one.name_len], name)) return one.value[0..one.value_len];
        return "";
    }

    pub fn prefer(self: *MemoryAccess, name: []const u8, value: []const u8) void {
        const slot = for (&self.preferences) |*one| {
            if (one.name_len == 0 or std.mem.eql(u8, one.name[0..one.name_len], name)) break one;
        } else unreachable;
        @memcpy(slot.name[0..name.len], name);
        slot.name_len = name.len;
        @memcpy(slot.value[0..value.len], value);
        slot.value_len = value.len;
    }

    fn settings(context: *anyopaque, scratch: Allocator) anyerror![]const Named {
        const self = of(context);
        if (self.fail_preferences) |err| return err;
        var found: std.ArrayList(Named) = .empty;
        for (&self.preferences) |*one| {
            if (one.name_len == 0) break;
            try found.append(scratch, .{ .name = try scratch.dupe(u8, one.name[0..one.name_len]), .value = try scratch.dupe(u8, one.value[0..one.value_len]) });
        }
        return found.items;
    }

    fn keepSettings(context: *anyopaque, given: []const Named) anyerror!void {
        try write(context);
        for (given) |one| of(context).prefer(one.name, one.value);
    }

    /// The data of the Java, the first time it is asked.
    fn importLegacy(context: *anyopaque, _: []const u8) anyerror!bool {
        const self = of(context);
        if (self.fails) |err| return err;
        defer self.legacy = false;
        return self.legacy;
    }
};
