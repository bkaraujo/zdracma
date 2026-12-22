//! Who uses the app and in which ledger: the roles, what the screens of access show, and what a form checks before it
//! asks the database. Who sees and writes what is decided by the database (row-level security); this only refuses
//! what need not go there.
const std = @import("std");

const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const Refusal = @import("domain/shared/refusal.zig").Refusal;

/// What a member may do in a ledger: the owner also invites, takes members out and removes the ledger; the editor
/// reads and writes; the reader only reads.
pub const Role = enum {
    owner,
    editor,
    reader,

    /// As the screens say it.
    pub fn name(self: Role) []const u8 {
        return switch (self) {
            .owner => "Dono",
            .editor => "Editor",
            .reader => "Leitor",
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
};

/// What a user asks to do in a ledger: read it, write in it, or manage it (invite, take members out, remove it).
pub const Need = enum { read, write, manage };

/// Who asks, in the server, where the database does not know the user: the user of the session and, for what is done in
/// one ledger, that ledger and the user's role in it, as the guard of the route found them. The use case checks it again
/// before it asks the directory, which keeps every query inside this user and this ledger.
pub const Actor = struct {
    user: Id,
    ledger: ?Id = null,
    role: ?Role = null,

    /// Null when the actor may do `need` in `ledger`; else why not. A ledger it is not in is not found, as one that does
    /// not exist.
    pub fn check(self: Actor, ledger: Id, need: Need) ?Refusal {
        const in = self.ledger orelse return Refusal.notFound("access.denied");
        const role = self.role orelse return Refusal.notFound("access.denied");
        if (!std.mem.eql(u8, &in, &ledger)) return Refusal.notFound("access.denied");
        if (!role.allows(need)) return Refusal.rule("access.denied");
        return null;
    }
};

/// The roles an invitation may give: never owner.
pub const invitable = [_]Role{ .editor, .reader };

/// The user of the session: its login and its name.
/// `admin`: may enter the administrator mode (`domain/admin`), as the mode that signs in tells.
pub const User = struct { login: []const u8, name: []const u8, admin: bool = false };

/// The first word of the name, as the menu shows who is in.
pub fn firstName(name: []const u8) []const u8 {
    const clean = trimmed(name);
    return clean[0 .. std.mem.indexOfAny(u8, clean, " \t") orelse clean.len];
}

/// A ledger of the user, as Escolher livro lists it.
pub const Ledger = struct { id: Id, name: []const u8, role: Role, members: u32 };

/// A member of a ledger; `me` is the user of the session.
pub const Member = struct { user: Id, login: []const u8, name: []const u8, role: Role, me: bool };

/// An invitation to the user of the session.
pub const Invitation = struct { id: Id, ledger: []const u8, from: []const u8, role: Role };

/// An invitation of a ledger not answered yet, as its owners see it.
pub const Pending = struct { id: Id, login: []const u8, role: Role, sent: date.Date };

/// The name of the ledger the data of the Java dracma become.
pub const legacy_ledger = "Dracma Java";

pub const password_min = 8;
pub const login_max = 63;
pub const name_max = 80;
pub const ledger_name_max = 60;

/// A login is the name of a role of PostgreSQL written as it is: lowercase letters, digits and `_`, a letter or `_`
/// first, up to 63, none of the names PostgreSQL or `dracma` keep.
pub fn validLogin(login: []const u8) bool {
    if (login.len == 0 or login.len > login_max) return false;
    if (std.mem.startsWith(u8, login, "pg_") or std.mem.startsWith(u8, login, "dracma_")) return false;
    if (std.ascii.isDigit(login[0])) return false;
    for (login) |byte| {
        if (!std.ascii.isLower(byte) and !std.ascii.isDigit(byte) and byte != '_') return false;
    }
    return true;
}

/// The form of Entrar: both filled.
pub fn checkSignIn(login: []const u8, password: []const u8) ?Refusal {
    if (trimmed(login).len == 0 or password.len == 0) return Refusal.validation("access.sign_in.empty");
    return null;
}

pub const NewUser = struct { login: []const u8, name: []const u8, password: []const u8, repeat: []const u8 };

/// The form of Criar usuário.
pub fn checkNewUser(user: NewUser) ?Refusal {
    if (!validLogin(user.login)) return Refusal.validation("access.login.invalid");
    const name = trimmed(user.name);
    if (name.len == 0) return Refusal.validation("access.name.required");
    if (name.len > name_max) return Refusal.validation("access.name.long");
    if (user.password.len < password_min) return Refusal.validation("access.password.short");
    if (!std.mem.eql(u8, user.password, user.repeat)) return Refusal.validation("access.password.repeat");
    return null;
}

/// The name of a ledger: filled, up to 60, and none of the other ledgers of the user (`taken`) with it, case aside.
pub fn checkLedgerName(name: []const u8, taken: []const []const u8) ?Refusal {
    const clean = trimmed(name);
    if (clean.len == 0) return Refusal.validation("access.ledger.name.required");
    if (clean.len > ledger_name_max) return Refusal.validation("access.ledger.name.long");
    for (taken) |other| {
        if (std.ascii.eqlIgnoreCase(trimmed(other), clean)) return Refusal.rule("access.ledger.name.taken");
    }
    return null;
}

/// An invitation: a login, and a role an invitation may give.
pub fn checkInvite(login: []const u8, role: Role) ?Refusal {
    if (trimmed(login).len == 0) return Refusal.validation("access.invite.login");
    if (role == .owner) return Refusal.validation("access.invite.role");
    return null;
}

/// Removing a ledger asks its name typed again.
pub fn checkRemoval(name: []const u8, typed: []const u8) ?Refusal {
    if (!std.mem.eql(u8, trimmed(name), trimmed(typed))) return Refusal.validation("access.ledger.confirm");
    return null;
}

pub fn trimmed(text: []const u8) []const u8 {
    return std.mem.trim(u8, text, " \t");
}
