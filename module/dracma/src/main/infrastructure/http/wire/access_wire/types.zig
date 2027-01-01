//! The types of `wire/access_wire`. The functions are in the other files of the directory; a type names the ones that
//! are its methods.
const access_wire = @import("infrastructure/http/wire/access_wire/access_wire.zig");
const roles = @import("infrastructure/http/wire/access_wire/role.zig");

/// A role on the wire: 0 is none (proto3 needs it).
pub const Role = enum(u32) {
    none = 0,
    owner = 1,
    editor = 2,
    reader = 3,

    pub const of = roles.of;
    pub const role = roles.role;
};

/// Entrar: the CPF and the password typed.
pub const Credentials = struct {
    login: []const u8 = "",
    password: []const u8 = "",
    pub const protobuf = .{ .login = .{ 1, .string }, .password = .{ 2, .string } };
};

/// The session the server opened: the token goes in `Authorization: Bearer` from then on.
pub const Session = struct {
    token: []const u8 = "",
    /// The CPF of who signed in, as the screens show it.
    login: []const u8 = "",
    name: []const u8 = "",
    /// May enter the administrator mode (`dracma.admin.cpfs`).
    admin: bool = false,
    pub const protobuf = .{ .token = .{ 1, .string }, .login = .{ 2, .string }, .name = .{ 3, .string }, .admin = 4 };
};

/// Criar usuário as it was typed, the password twice: the server checks it.
pub const NewUser = struct {
    login: []const u8 = "",
    name: []const u8 = "",
    password: []const u8 = "",
    repeat: []const u8 = "",
    /// The one-use code an administrator gave for this CPF.
    code: []const u8 = "",
    pub const protobuf = .{
        .login = .{ 1, .string },
        .name = .{ 2, .string },
        .password = .{ 3, .string },
        .repeat = .{ 4, .string },
        .code = .{ 5, .string },
    };
};

/// A ledger of the user: `role` is that of the user in it, `members` how many are in it.
pub const Ledger = struct {
    id: [16]u8 = @splat(0),
    name: []const u8 = "",
    role: Role = .none,
    members: u32 = 0,
    pub const protobuf = .{ .id = 1, .name = .{ 2, .string }, .role = 3, .members = 4 };
};

/// The ledgers of the user.
pub const Ledgers = struct {
    items: []const Ledger = &.{},
    pub const protobuf = .{ .items = 1 };
};

/// An invitation received by the user: the names of the ledger and of who sent it, and the role it gives.
pub const Invitation = struct {
    id: [16]u8 = @splat(0),
    ledger: []const u8 = "",
    from: []const u8 = "",
    role: Role = .none,
    pub const protobuf = .{ .id = 1, .ledger = .{ 2, .string }, .from = .{ 3, .string }, .role = 4 };
};

/// The invitations the user has not answered yet.
pub const Invitations = struct {
    items: []const Invitation = &.{},
    pub const protobuf = .{ .items = 1 };
};

/// Someone in a ledger; `me` when it is the user who asks.
pub const Member = struct {
    user: [16]u8 = @splat(0),
    login: []const u8 = "",
    name: []const u8 = "",
    role: Role = .none,
    me: bool = false,
    pub const protobuf = .{ .user = 1, .login = .{ 2, .string }, .name = .{ 3, .string }, .role = 4, .me = 5 };
};

/// The members of a ledger.
pub const Members = struct {
    items: []const Member = &.{},
    pub const protobuf = .{ .items = 1 };
};

/// An invitation sent from a ledger and not answered yet: who was invited, and to which role.
pub const Pending = struct {
    id: [16]u8 = @splat(0),
    login: []const u8 = "",
    role: Role = .none,
    /// Days since 1970-01-01.
    sent: i32 = 0,
    pub const protobuf = .{ .id = 1, .login = .{ 2, .string }, .role = 3, .sent = .{ 4, .sint } };
};

/// The invitations of a ledger still without an answer.
pub const Pendings = struct {
    items: []const Pending = &.{},
    pub const protobuf = .{ .items = 1 };
};

/// The name of a new ledger, or the new name of one.
pub const Name = struct {
    name: []const u8 = "",
    pub const protobuf = .{ .name = .{ 1, .string } };
};

/// The answer to an invitation: accepted, or declined.
pub const Answer = struct {
    accept: bool = false,
    pub const protobuf = .{ .accept = 1 };
};

/// An invitation to send: the CPF as typed and the role, which cannot be that of an owner.
pub const Invite = struct {
    login: []const u8 = "",
    role: Role = .none,
    pub const protobuf = .{ .login = .{ 1, .string }, .role = 2 };
};

/// The name of the ledger and what was typed to confirm its removal.
pub const Removal = struct {
    name: []const u8 = "",
    typed: []const u8 = "",
    pub const protobuf = .{ .name = .{ 1, .string }, .typed = .{ 2, .string } };
};

/// A preference of the user by its name (as DURATION_TOAST, or THEME), and its value as typed or as kept.
pub const Setting = struct {
    name: []const u8 = "",
    value: []const u8 = "",
    pub const protobuf = .{ .name = .{ 1, .string }, .value = .{ 2, .string } };
};

/// Preferences of the user: those it set, or those being kept together.
pub const Settings = struct {
    settings: []const Setting = &.{},
    pub const protobuf = .{ .settings = 1 };
};

/// The kind of a refusal, with the numbers of the one of the domain: `Refused` converts it by number.
pub const Kind = enum(u32) {
    validation = 0,
    rule = 1,
    not_found = 2,
};

/// A parameter of a refusal, written as the message shows it ("R$ 1.234,56", "999").
pub const Param = struct {
    name: []const u8 = "",
    value: []const u8 = "",
    pub const protobuf = .{ .name = .{ 1, .string }, .value = .{ 2, .string } };
};

/// Why the server refused: its kind, the key of its message, which the client shows in its own language, and the
/// values of its placeholders.
pub const Refused = struct {
    kind: Kind = .validation,
    key: []const u8 = "",
    params: []const Param = &.{},
    pub const protobuf = .{ .kind = 1, .key = .{ 2, .string }, .params = 3 };

    pub const of = access_wire.of;
    pub const refusal = access_wire.refusal;
};

/// What the client cannot take from the server: a role of none, a date out of range.
pub const Error = error{Invalid};
