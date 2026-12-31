//! The types of `access`, with its limits. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const cpf = @import("application/access/cpf.zig");
const roles = @import("application/access/role.zig");
const Id = @import("domain/shared.zig").id.Id;
const Limit = @import("domain/shared.zig").limit.Limit;
const date = @import("domain/shared.zig").date;

/// What a member may do in a ledger: the owner also invites, takes members out and removes the ledger; the editor
/// reads and writes; the reader only reads.
pub const Role = enum {
    owner,
    editor,
    reader,

    pub const name = roles.name;
    pub const code = roles.code;
    pub const ofCode = roles.ofCode;
    pub const writes = roles.writes;
    pub const allows = roles.allows;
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

    pub const check = roles.check;
};

/// The roles an invitation may give: never owner.
pub const invitable = [_]Role{ .editor, .reader };

/// The user of the session: its login (the CPF, only the digits) and its name.
/// `admin`: may enter the administrator mode (`application/admin.zig`), as the mode that signs in tells.
/// `shown`: the CPF as the screens show it (`000.000.000-00`), worked out by the use case that signs in.
pub const User = struct { login: []const u8, name: []const u8, admin: bool = false, shown: Shown = .{} };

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

/// The login of the initial administrator, whose password is `dracma.admin.password`: no CPF (all its digits are the
/// same), so nobody can register it.
pub const initial_admin_cpf = "00000000000";

/// The login of the test user, which exists only where someone wrote it into the database by hand (with a ledger for each
/// situation to test): no CPF either, so nobody can register it, nor be invited by it.
pub const test_cpf = "99999999999";

/// A CPF written for the screens, kept by value.
pub const Shown = struct {
    bytes: [cpf_shown_len]u8 = undefined,
    len: u8 = 0,

    pub const of = cpf.of;
    pub const text = cpf.text;
};

/// The form of Criar usuário as it was typed: `checkNewUser` tells what is wrong with it.
pub const NewUser = struct {
    login: []const u8,
    name: []const u8,
    password: []const u8,
    repeat: []const u8,
    /// The one-use code of the server mode (`signup_code`).
    code: []const u8 = "",
};
