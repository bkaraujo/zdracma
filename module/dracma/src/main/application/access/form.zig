//! What the forms of access check before anything goes to the database, their CPF aside (`cpf.zig`).
const std = @import("std");

const types = @import("application/access/types.zig");
const texts = @import("commons/text.zig");
const Refusal = @import("domain/shared.zig").refusal.Refusal;

/// The form of Entrar: both filled.
pub fn checkSignIn(login: []const u8, password: []const u8) ?Refusal {
    if (trimmed(login).len == 0 or password.len == 0) return Refusal.validation("access.sign_in.empty");
    return null;
}

/// The form of Criar usuário, its CPF aside (`validCpfText`).
pub fn checkNewUser(user: types.NewUser) ?Refusal {
    const name = trimmed(user.name);
    if (name.len == 0) return Refusal.validation("access.name.required");
    if (types.user_name.over(texts.length(name))) return Refusal.validation("access.name.long");
    if (types.password_length.under(user.password.len)) return Refusal.validation("access.password.short");
    if (!std.mem.eql(u8, user.password, user.repeat)) return Refusal.validation("access.password.repeat");
    return null;
}

/// The name of a ledger: filled, up to 60, and none of the other ledgers of the user (`taken`) with it, case aside.
pub fn checkLedgerName(name: []const u8, taken: []const []const u8) ?Refusal {
    const clean = trimmed(name);
    if (clean.len == 0) return Refusal.validation("access.ledger.name.required");
    if (types.ledger_name.over(texts.length(clean))) return Refusal.validation("access.ledger.name.long");
    for (taken) |other| {
        if (std.ascii.eqlIgnoreCase(trimmed(other), clean)) return Refusal.rule("access.ledger.name.taken");
    }
    return null;
}

/// An invitation: a CPF typed (`validCpfText` tells whether it is one), and a role an invitation may give.
pub fn checkInvite(login: []const u8, role: types.Role) ?Refusal {
    if (trimmed(login).len == 0) return Refusal.validation("access.invite.login");
    if (role == .owner) return Refusal.validation("access.invite.role");
    return null;
}

/// Removing a ledger asks its name typed again.
pub fn checkRemoval(name: []const u8, typed: []const u8) ?Refusal {
    if (!std.mem.eql(u8, trimmed(name), trimmed(typed))) return Refusal.validation("access.ledger.confirm");
    return null;
}

/// The first word of the name, as the menu shows who is in.
pub fn firstName(name: []const u8) []const u8 {
    const clean = trimmed(name);
    return clean[0 .. std.mem.indexOfAny(u8, clean, " \t") orelse clean.len];
}

pub fn trimmed(text: []const u8) []const u8 {
    return std.mem.trim(u8, text, " \t");
}
