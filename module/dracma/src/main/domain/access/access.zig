//! Who uses the app and in which ledger: the roles, what the screens of access show, and what a form checks before it
//! asks the database. Who sees and writes what is decided by the database (row-level security); this only refuses
//! what need not go there.
const std = @import("std");

const texts = @import("commons/text.zig");
const Limit = @import("domain/shared.zig").limit.Limit;
const Refusal = @import("domain/shared.zig").refusal.Refusal;
const date = @import("domain/shared.zig").date;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// What a member may do in a ledger: the owner also invites, takes members out and removes the ledger; the editor
/// reads and writes; the reader only reads.
pub const Role = enum {
    owner,
    editor,
    reader,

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

/// The user of the session: its login (the CPF, only the digits) and its name.
/// `admin`: may enter the administrator mode (`domain/admin`), as the mode that signs in tells.
/// `shown`: the CPF as the screens show it (`000.000.000-00`), worked out by the use case that signs in.
pub const User = struct { login: []const u8, name: []const u8, admin: bool = false, shown: Shown = .{} };

/// The first word of the name, as the menu shows who is in.
pub fn firstName(name: []const u8) []const u8 {
    const clean = trimmed(name);
    return clean[0 .. std.mem.indexOfAny(u8, clean, " \t") orelse clean.len];
}

/// A ledger of the user, as Escolher livro lists it.
pub const Ledger = struct { id: Id, name: []const u8, role: Role, members: u32 };

/// A member of a ledger; `me` is the user of the session. `login`: the CPF as the screens show it, whole for the user
/// of the session and masked (`maskedCpf`) for the others.
pub const Member = struct { user: Id, login: []const u8, name: []const u8, role: Role, me: bool };

/// An invitation to the user of the session.
pub const Invitation = struct { id: Id, ledger: []const u8, from: []const u8, role: Role };

/// An invitation of a ledger not answered yet, as its owners see it; `login`: the CPF of who is invited, masked.
pub const Pending = struct { id: Id, login: []const u8, role: Role, sent: date.Date };

/// The name of the ledger the data of the Java dracma become.
pub const legacy_ledger = "Dracma Java";

/// The length of a password, in bytes.
pub const password_length = Limit.of(.{ .id = "access.password", .min = 8 });
pub const password_min = password_length.min;
/// The digits of a CPF, as the login is kept (`app.app_user.txt_cpf`) and, in the standalone mode, as the role of
/// PostgreSQL is named.
pub const cpf_len = 11;
/// A CPF as the screens show it: `000.000.000-00`.
pub const cpf_shown_len = 14;
/// The longest login kept: the digits of a CPF.
pub const login_max = cpf_len;
/// The names, in characters, as the columns of the database count them.
pub const user_name = Limit.of(.{ .id = "access.name", .max = 80 });
pub const name_max = user_name.max;
/// The name of a ledger, in characters.
pub const ledger_name = Limit.of(.{ .id = "access.ledger.name", .max = 60 });
pub const ledger_name_max = ledger_name.max;

/// A CPF written for the screens, kept by value.
pub const Shown = struct {
    bytes: [cpf_shown_len]u8 = undefined,
    len: u8 = 0,

    /// `kept` as it is, up to 14: a CPF the server already wrote for the screens.
    pub fn of(kept: []const u8) Shown {
        var out: Shown = .{ .len = @intCast(@min(kept.len, cpf_shown_len)) };
        @memcpy(out.bytes[0..out.len], kept[0..out.len]);
        return out;
    }

    pub fn text(self: *const Shown) []const u8 {
        return self.bytes[0..self.len];
    }

    fn push(self: *Shown, byte: u8) void {
        self.bytes[self.len] = byte;
        self.len += 1;
    }
};

/// The digits of a CPF typed or pasted with its dots and dash or without them (spaces around aside), into `out`; null
/// when it holds any other character or not 11 digits. The check digits are not looked at (`validCpf`).
pub fn cpfDigits(out: *[cpf_len]u8, text: []const u8) ?[]const u8 {
    var len: usize = 0;
    for (trimmed(text)) |byte| {
        if (byte == '.' or byte == '-') continue;
        if (!std.ascii.isDigit(byte) or len == cpf_len) return null;
        out[len] = byte;
        len += 1;
    }
    return if (len == cpf_len) out[0..len] else null;
}

/// Whether `digits` are a CPF: 11 digits, not all the same, and the two check digits right.
pub fn validCpf(digits: []const u8) bool {
    if (digits.len != cpf_len) return false;
    for (digits) |byte| if (!std.ascii.isDigit(byte)) return false;
    if (std.mem.allEqual(u8, digits, digits[0])) return false;
    return checkDigit(digits[0..9]) == digits[9] and checkDigit(digits[0..10]) == digits[10];
}

/// The check digit after `digits`: the sum of each digit times its weight (from `digits.len + 1` down to 2), times 10,
/// modulo 11, where 10 is 0.
fn checkDigit(digits: []const u8) u8 {
    var sum: usize = 0;
    for (digits, 0..) |byte, at| sum += (byte - '0') * (digits.len + 1 - at);
    return @intCast('0' + (sum * 10 % 11) % 10);
}

/// The login of the initial administrator, whose password is `dracma.admin.password`: no CPF (all its digits are the
/// same), so nobody can register it.
pub const initial_admin_cpf = "00000000000";

/// The login of the test user, which exists only where someone wrote it into the database by hand (with a ledger for each
/// situation to test): no CPF either, so nobody can register it, nor be invited by it.
pub const test_cpf = "99999999999";

/// The login that Entrar takes: a CPF, or the one of the initial administrator or of the test user, by its digits, into
/// `out`.
pub fn signInText(out: *[cpf_len]u8, text: []const u8) ?[]const u8 {
    const digits = cpfDigits(out, text) orelse return null;
    const known = std.mem.eql(u8, digits, initial_admin_cpf) or std.mem.eql(u8, digits, test_cpf);
    return if (validCpf(digits) or known) digits else null;
}

/// The text typed as a CPF, if it is one: its digits, into `out`.
pub fn validCpfText(out: *[cpf_len]u8, text: []const u8) ?[]const u8 {
    const digits = cpfDigits(out, text) orelse return null;
    return if (validCpf(digits)) digits else null;
}

/// `digits` as the screens show a CPF, `000.000.000-00`.
pub fn shownCpf(digits: []const u8) Shown {
    return typedCpf(digits);
}

/// The CPF of someone else, as the members and the invitations of a ledger show it: `***.000.000-**`; its digits
/// typed with the dots and the dash or without them. Short of 11 digits, as `typedCpf`.
pub fn maskedCpf(text: []const u8) Shown {
    var digits: [cpf_len]u8 = undefined;
    const found = digitsOf(&digits, text);
    return written(found, found.len == cpf_len);
}

/// What is typed in a field of CPF, as the field shows it while it is typed or pasted: its digits, up to 11, with the
/// dots and the dash where they go, as far as the digits reach (`123.4`). Anything else typed is left out.
pub fn typedCpf(text: []const u8) Shown {
    var digits: [cpf_len]u8 = undefined;
    return written(digitsOf(&digits, text), false);
}

/// The first 11 digits of `text`, the rest left out.
fn digitsOf(out: *[cpf_len]u8, text: []const u8) []const u8 {
    var len: usize = 0;
    for (text) |byte| {
        if (!std.ascii.isDigit(byte)) continue;
        if (len == cpf_len) break;
        out[len] = byte;
        len += 1;
    }
    return out[0..len];
}

/// Up to 11 digits with the dots and the dash before the digits that follow them; masked: only the middle six shown.
fn written(digits: []const u8, masked: bool) Shown {
    var out: Shown = .{};
    for (digits, 0..) |digit, at| {
        if (at == 3 or at == 6) out.push('.');
        if (at == 9) out.push('-');
        out.push(if (masked and (at < 3 or at > 8)) '*' else digit);
    }
    return out;
}

/// A login is a CPF, only its digits: so, in the standalone mode, also the name of a role of PostgreSQL with nothing
/// to escape.
pub fn validLogin(login: []const u8) bool {
    return validCpf(login);
}

/// The form of Entrar: both filled.
pub fn checkSignIn(login: []const u8, password: []const u8) ?Refusal {
    if (trimmed(login).len == 0 or password.len == 0) return Refusal.validation("access.sign_in.empty");
    return null;
}

/// The form of Criar usuário as it was typed: `checkNewUser` tells what is wrong with it.
pub const NewUser = struct {
    login: []const u8,
    name: []const u8,
    password: []const u8,
    repeat: []const u8,
    /// The one-use code of the server mode (`signup_code`).
    code: []const u8 = "",
};

/// The form of Criar usuário, its CPF aside (`validCpfText`).
pub fn checkNewUser(user: NewUser) ?Refusal {
    const name = trimmed(user.name);
    if (name.len == 0) return Refusal.validation("access.name.required");
    if (user_name.over(texts.length(name))) return Refusal.validation("access.name.long");
    if (password_length.under(user.password.len)) return Refusal.validation("access.password.short");
    if (!std.mem.eql(u8, user.password, user.repeat)) return Refusal.validation("access.password.repeat");
    return null;
}

/// The name of a ledger: filled, up to 60, and none of the other ledgers of the user (`taken`) with it, case aside.
pub fn checkLedgerName(name: []const u8, taken: []const []const u8) ?Refusal {
    const clean = trimmed(name);
    if (clean.len == 0) return Refusal.validation("access.ledger.name.required");
    if (ledger_name.over(texts.length(clean))) return Refusal.validation("access.ledger.name.long");
    for (taken) |other| {
        if (std.ascii.eqlIgnoreCase(trimmed(other), clean)) return Refusal.rule("access.ledger.name.taken");
    }
    return null;
}

/// An invitation: a CPF typed (`validCpfText` tells whether it is one), and a role an invitation may give.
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
