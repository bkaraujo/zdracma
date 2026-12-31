//! The functions of `Role` and of `Actor`: what each role is called and may do, and whether who asks may do it.
const std = @import("std");

const types = @import("application/access/types.zig");
const Actor = types.Actor;
const Need = types.Need;
const Role = types.Role;
const Id = @import("domain/shared.zig").id.Id;
const Refusal = @import("domain/shared.zig").refusal.Refusal;

/// As the screens say it.
pub fn name(self: Role) []const u8 {
    const messages = @import("domain/shared.zig").messages;
    return switch (self) {
        .owner => messages.text("access.role.owner"),
        .editor => messages.text("access.role.editor"),
        .reader => messages.text("access.role.reader"),
    };
}

/// As the database keeps it (`txt_role`).
pub fn code(self: Role) []const u8 {
    return switch (self) {
        .owner => "OWNER",
        .editor => "EDITOR",
        .reader => "READER",
    };
}

pub fn ofCode(text: []const u8) ?Role {
    for (std.enums.values(Role)) |role| {
        if (std.mem.eql(u8, role.code(), text)) return role;
    }
    return null;
}

pub fn writes(self: Role) bool {
    return self != .reader;
}

pub fn allows(self: Role, need: Need) bool {
    return switch (need) {
        .read => true,
        .write => self.writes(),
        .manage => self == .owner,
    };
}

/// Null when the actor may do `need` in `ledger`; else why not. A ledger it is not in is not found, as one that does
/// not exist.
pub fn check(self: Actor, ledger: Id, need: Need) ?Refusal {
    const in = self.ledger orelse return Refusal.notFound("access.denied");
    const role = self.role orelse return Refusal.notFound("access.denied");
    if (!std.mem.eql(u8, &in, &ledger)) return Refusal.notFound("access.denied");
    if (!role.allows(need)) return Refusal.rule("access.denied");
    return null;
}
