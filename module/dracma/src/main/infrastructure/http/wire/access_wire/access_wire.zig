//! The functions of `wire/access_wire`; the types name the ones that are their methods.
const Allocator = @import("std").mem.Allocator;

const access = @import("application/access.zig");
const date = @import("commons/time.zig").date;
const Named = @import("domain/preferences.zig").Named;
const refusals = @import("domain/shared.zig").refusal;
const types = @import("infrastructure/http/wire/access_wire/types.zig");
const Error = types.Error;
const Invitation = types.Invitation;
const Ledger = types.Ledger;
const Member = types.Member;
const Pending = types.Pending;
const Refused = types.Refused;
const Role = types.Role;
const Setting = types.Setting;
const Settings = types.Settings;

pub fn of(given: refusals.Refusal) Refused {
    return .{ .kind = @enumFromInt(@intFromEnum(given.kind)), .key = given.key };
}

/// The refusal again, without its parameters, which `client/remote.zig` keeps.
pub fn refusal(self: Refused) refusals.Refusal {
    return .{ .kind = @enumFromInt(@intFromEnum(self.kind)), .key = self.key };
}

pub fn ledgerOf(ledger: access.Ledger) Ledger {
    return .{ .id = ledger.id, .name = ledger.name, .role = .of(ledger.role), .members = ledger.members };
}

pub fn settingsOf(scratch: Allocator, given: []const Named) Allocator.Error!Settings {
    const out = try scratch.alloc(Setting, given.len);
    for (out, given) |*slot, one| slot.* = .{ .name = one.name, .value = one.value };
    return .{ .settings = out };
}

pub fn settingsFrom(scratch: Allocator, list: Settings) Allocator.Error![]const Named {
    const out = try scratch.alloc(Named, list.settings.len);
    for (out, list.settings) |*slot, one| slot.* = .{ .name = one.name, .value = one.value };
    return out;
}

pub fn invitationOf(invitation: access.Invitation) Invitation {
    return .{ .id = invitation.id, .ledger = invitation.ledger, .from = invitation.from, .role = .of(invitation.role) };
}

pub fn memberOf(member: access.Member) Member {
    return .{ .user = member.user, .login = member.login, .name = member.name, .role = .of(member.role), .me = member.me };
}

pub fn pendingOf(pending: access.Pending) Pending {
    return .{ .id = pending.id, .login = pending.login, .role = .of(pending.role), .sent = date.serial(pending.sent) };
}

pub fn ledgerFrom(ledger: Ledger) Error!access.Ledger {
    return .{ .id = ledger.id, .name = ledger.name, .role = try roleFrom(ledger.role), .members = ledger.members };
}

pub fn invitationFrom(invitation: Invitation) Error!access.Invitation {
    return .{ .id = invitation.id, .ledger = invitation.ledger, .from = invitation.from, .role = try roleFrom(invitation.role) };
}

pub fn memberFrom(member: Member) Error!access.Member {
    return .{ .user = member.user, .login = member.login, .name = member.name, .role = try roleFrom(member.role), .me = member.me };
}

pub fn pendingFrom(pending: Pending) Error!access.Pending {
    const sent = date.ofSerial(pending.sent) orelse return error.Invalid;
    return .{ .id = pending.id, .login = pending.login, .role = try roleFrom(pending.role), .sent = sent };
}

fn roleFrom(role: Role) Error!access.Role {
    return role.role() orelse error.Invalid;
}
