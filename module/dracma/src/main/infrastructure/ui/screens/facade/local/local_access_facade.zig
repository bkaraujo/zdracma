//! The facade of the screens of access that answers by calling the use case, with no HTTP. What the storage fails is
//! refused as `storage.unavailable`, or `storage.unclaimed` when the database is no longer this app's (and logged), so the screens say it and go on.
const std = @import("std");
const Allocator = std.mem.Allocator;

const facades = @import("application/ports/access_facade.zig");
const use_cases = @import("application/usecases/access_use_case.zig");
const logger = @import("commons/logger.zig");
const access = @import("domain/access/access.zig");
const Named = @import("domain/preferences/settings.zig").Named;
const Id = @import("domain/shared/id.zig").Id;
const Refusal = @import("domain/shared/refusal.zig").Refusal;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.ui.screens.facade.local";

/// Who takes the database for this app (the claim of `standalone`); none, it is always this app's.
pub const Claim = struct {
    context: *anyopaque,
    take_fn: *const fn (*anyopaque) bool,
};

/// The use case behind the port; it must outlive the facade it gives, which points to it.
pub const LocalAccessFacade = struct {
    use_case: use_cases.AccessUseCase,
    claimer: ?Claim = null,
    /// Who may enter the administrator mode (`dracma.admin.cpfs`).
    admins: []const []const u8 = &.{},

    /// Valid while `self` is.
    pub fn facade(self: *LocalAccessFacade) facades.AccessFacade {
        return .{
            .context = self,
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
        };
    }

    fn of(context: *anyopaque) *LocalAccessFacade {
        return @ptrCast(@alignCast(context));
    }

    fn claim(context: *anyopaque) facades.Reach {
        const found = of(context).claimer orelse return .ready;
        return if (found.take_fn(found.context)) .ready else .in_use;
    }

    fn signIn(context: *anyopaque, login: []const u8, password: []const u8) facades.SignedIn {
        const self = of(context);
        var signed = self.use_case.signIn(login, password) catch |err| return .{ .refused = unavailable(err) };
        if (signed == .done) signed.done.admin = @import("domain/admin/admin.zig").allowed(self.admins, signed.done.login);
        return signed;
    }

    fn signOut(context: *anyopaque) void {
        of(context).use_case.signOut();
    }

    fn createUser(context: *anyopaque, user: access.NewUser) ?Refusal {
        return of(context).use_case.createUser(user) catch |err| unavailable(err);
    }

    fn ledgers(context: *anyopaque, scratch: Allocator) anyerror![]const access.Ledger {
        return of(context).use_case.ledgers(scratch);
    }

    fn invitations(context: *anyopaque, scratch: Allocator) anyerror![]const access.Invitation {
        return of(context).use_case.invitations(scratch);
    }

    fn createLedger(context: *anyopaque, scratch: Allocator, name: []const u8) ?Refusal {
        return of(context).use_case.createLedger(scratch, name) catch |err| unavailable(err);
    }

    fn answer(context: *anyopaque, invitation: Id, accept: bool) ?Refusal {
        return of(context).use_case.answer(invitation, accept) catch |err| unavailable(err);
    }

    fn members(context: *anyopaque, scratch: Allocator, ledger: Id) anyerror![]const access.Member {
        return of(context).use_case.members(scratch, ledger);
    }

    fn pending(context: *anyopaque, scratch: Allocator, ledger: Id) anyerror![]const access.Pending {
        return of(context).use_case.pending(scratch, ledger);
    }

    fn invite(context: *anyopaque, ledger: Id, login: []const u8, role: ?access.Role) ?Refusal {
        return of(context).use_case.invite(ledger, login, role) catch |err| unavailable(err);
    }

    fn revoke(context: *anyopaque, _: Id, invitation: Id) ?Refusal {
        return of(context).use_case.revoke(invitation) catch |err| unavailable(err);
    }

    fn removeMember(context: *anyopaque, ledger: Id, user: Id) ?Refusal {
        return of(context).use_case.removeMember(ledger, user) catch |err| unavailable(err);
    }

    fn rename(context: *anyopaque, ledger: Id, name: []const u8) ?Refusal {
        var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
        defer arena.deinit();
        return of(context).use_case.rename(arena.allocator(), ledger, name) catch |err| unavailable(err);
    }

    fn removeLedger(context: *anyopaque, ledger: Id, removal: facades.Removal) ?Refusal {
        var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
        defer arena.deinit();
        return of(context).use_case.removeLedger(arena.allocator(), ledger, removal.typed) catch |err| unavailable(err);
    }
};

/// The use case of the preferences of the user, over the same directory.
fn preferencesOf(context: *anyopaque) @import("application/usecases/preferences_use_case.zig").AccountPreferencesUseCase {
    const self: *LocalAccessFacade = @ptrCast(@alignCast(context));
    return .{ .store = self.use_case.directory.settings };
}

fn settings(context: *anyopaque, scratch: Allocator) anyerror![]const Named {
    return preferencesOf(context).load(scratch);
}

fn keepSettings(context: *anyopaque, given: []const Named) ?Refusal {
    var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
    defer arena.deinit();
    const outcome = preferencesOf(context).keep(arena.allocator(), given) catch |err| return unavailable(err);
    return switch (outcome) {
        .done => null,
        .refused => |refused| refused,
    };
}

fn importLegacy(context: *anyopaque) bool {
    const self: *LocalAccessFacade = @ptrCast(@alignCast(context));
    return self.use_case.importLegacy() catch |err| {
        logger.warn(module_name, "data of the Java not imported: {t}", .{err});
        return false;
    };
}

/// An error of the storage, as the screens say it.
fn unavailable(err: anyerror) Refusal {
    logger.warn(module_name, "access failed: {t}", .{err});
    return Refusal.rule(switch (err) {
        error.Unclaimed => "storage.unclaimed",
        error.Expired => "access.session.expired",
        else => "storage.unavailable",
    });
}
