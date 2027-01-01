//! The functions of `screens/access/requests`.
const Allocator = @import("std").mem.Allocator;

const access = @import("application/access.zig");
const Facade = access.AccessFacade;
const types = @import("infrastructure/ui/screens/access/requests/types.zig");
const Args = types.Args;
const Lists = types.Lists;
const Reply = types.Reply;
const Wanted = types.Wanted;

pub fn perform(facade: Facade, scratch: Allocator, args: Args) Reply {
    return switch (args.request) {
        .reach => .{ .reach = facade.claim() },
        .sign_in => |found| .{ .signed = facade.signIn(found.login, found.password) },
        .create_user => |found| .{ .written = facade.createUser(.{
            .login = found.login,
            .name = found.name,
            .password = found.password,
            .repeat = found.repeat,
            .code = found.code,
        }) },
        .import_legacy => .{ .imported = facade.importLegacy() },
        .sign_out => blk: {
            facade.signOut();
            break :blk .done;
        },
        .answer => |found| .{ .written = facade.answer(found.invitation, found.accept) },
        .create_ledger => |found| .{ .written = facade.createLedger(scratch, found.name) },
        .rename => |found| .{ .written = facade.rename(found.ledger, found.name) },
        .invite => |found| .{ .written = facade.invite(found.ledger, found.login, found.role) },
        .revoke => |found| .{ .written = facade.revoke(found.ledger, found.invitation) },
        .remove_member => |found| .{ .written = facade.removeMember(found.ledger, found.user) },
        .leave_ledger => |found| .{ .written = facade.removeMember(found.ledger, found.user) },
        .remove_ledger => |found| .{ .written = facade.removeLedger(found.ledger, .{ .name = found.name, .typed = found.typed }) },
        .reload => .{ .written = facade.reload() },
    };
}

pub fn list(facade: Facade, scratch: Allocator, wanted: Wanted) anyerror!Lists {
    var found: Lists = .{};
    if (wanted.ledger) |ledger| {
        found.members = try facade.members(scratch, ledger.id);
        if (ledger.owner) found.pending = try facade.pending(scratch, ledger.id);
        return found;
    }
    found.ledgers = try facade.ledgers(scratch);
    found.invitations = try facade.invitations(scratch);
    return found;
}
