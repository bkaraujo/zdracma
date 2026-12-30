//! The SQL of the access context and the rows it reads, as text cells, into the types of `domain/access`; what the
//! server refuses (its SQLSTATE) into the errors of the port. The strings are copied to the scratch of the caller.
const std = @import("std");
const Allocator = std.mem.Allocator;

const access = @import("domain/access/access.zig");
const Named = @import("domain/preferences/settings.zig").Named;
const ids = @import("domain/shared/id.zig");
const cell_text = @import("infrastructure/persistence/cell_text.zig");

/// What stops a row from being read: a cell that is not of its type, or no memory.
pub const Error = error{BadRow} || Allocator.Error;

/// The name of the user of the session; a role that logs in but has no row in `app.app_user` is no user of `dracma`.
pub const who = "select txt_name from app.app_user where txt_cpf = session_user";

/// The ledgers of the user: id, name, its role, how many members.
pub const ledgers =
    \\select l.id_ledger, l.txt_name, m.txt_role,
    \\    (select count(*) from finance.ledger_member o where o.cod_ledger = l.id_ledger)
    \\from finance.ledger l
    \\join finance.ledger_member m on m.cod_ledger = l.id_ledger and m.cod_user = app.current_user_id()
    \\order by l.txt_name, l.id_ledger
;
/// The invitations the user of the session has not answered: id, name of the ledger, who sent it, the role.
pub const invitations = "select id_invite, txt_ledger, txt_from, txt_role from finance.my_invitations()";
/// The members of the ledger `$1`: id, CPF, name, role, and whether it is the user of the session.
pub const members = "select id_user, txt_cpf, txt_name, txt_role, id_user = app.current_user_id() from finance.ledger_members($1)";
/// The invitations of the ledger `$1` without an answer, which only its owner sees: id, CPF, role, the day it was sent.
pub const pending = "select id_invite, txt_cpf, txt_role, dat_sent from finance.ledger_invites($1)";
/// A new ledger named `$1`, of the user of the session: answers its id.
pub const create_ledger = "select finance.create_ledger($1)";
/// Accepts the invitation `$1` when `$2` is true, else declines it.
pub const answer = "select finance.answer_invite($1, $2)";
/// Invites to the ledger `$1` the user of the CPF `$2`, with the role `$3`.
pub const invite = "select finance.invite($1, $2, $3)";
/// Takes back the invitation `$1`, not answered yet.
pub const revoke = "select finance.revoke_invite($1)";
/// Takes the user `$2` out of the ledger `$1`: an owner takes out another, a member itself, and an owner never leaves.
pub const remove_member = "select finance.remove_member($1, $2)";
/// Removes the ledger `$1` with everything in it; only an owner does.
pub const remove_ledger = "select finance.remove_ledger($1)";
/// The data of the Java made, once, a ledger named `$1` of the user of the session: its id, or null when there was
/// nothing to import.
pub const import_legacy = "select finance.import_legacy($1)";
/// An owner or an editor renames; a ledger it does not write answers no row.
pub const rename =
    \\update finance.ledger set txt_name = $2, tms_updated_at = now()
    \\where id_ledger = $1 and id_ledger in (select finance.writable_ledgers())
    \\returning id_ledger
;
/// The preferences of the user of the session: name and value.
pub const settings = "select txt_name, txt_value from app.user_preference where cod_user = app.current_user_id() order by txt_name";
/// The preference `$1` of the user of the session is `$2`.
pub const keep_setting =
    \\insert into app.user_preference (cod_user, txt_name, txt_value) values (app.current_user_id(), $1, $2)
    \\on conflict (cod_user, txt_name) do update set txt_value = excluded.txt_value, tms_updated_at = now()
;

/// The error of the port for an SQLSTATE; null when it is an error of the storage.
pub fn refused(code: []const u8) ?anyerror {
    if (std.mem.eql(u8, code, "P0002")) return error.NotFound;
    if (std.mem.eql(u8, code, "23505") or std.mem.eql(u8, code, "42710")) return error.AlreadyExists;
    if (std.mem.eql(u8, code, "42501")) return error.Denied;
    if (contested(code)) return error.Conflict;
    return null;
}

/// Whether the transaction lost to another one that wrote the same rows: `serialization_failure` (what `repeatable read`
/// answers in place of waiting and going on) or `deadlock_detected`. Nothing of it was kept; reading again and trying
/// again may go through.
pub fn contested(code: []const u8) bool {
    return std.mem.eql(u8, code, "40001") or std.mem.eql(u8, code, "40P01");
}

/// `t` of a boolean of the server.
pub fn flag(text: []const u8) bool {
    return std.mem.eql(u8, text, "t");
}

pub fn id(text: []const u8) Error!ids.Id {
    return ids.parse(text) orelse error.BadRow;
}

fn role(text: []const u8) Error!access.Role {
    return access.Role.ofCode(text) orelse error.BadRow;
}

pub fn ledger(scratch: Allocator, cells: [4][]const u8) Error!access.Ledger {
    return .{
        .id = try id(cells[0]),
        .name = try scratch.dupe(u8, cells[1]),
        .role = try role(cells[2]),
        .members = try cell_text.whole(u32, cells[3]),
    };
}

pub fn setting(scratch: Allocator, cells: [2][]const u8) Error!Named {
    return .{ .name = try scratch.dupe(u8, cells[0]), .value = try scratch.dupe(u8, cells[1]) };
}

pub fn invitation(scratch: Allocator, cells: [4][]const u8) Error!access.Invitation {
    return .{
        .id = try id(cells[0]),
        .ledger = try scratch.dupe(u8, cells[1]),
        .from = try scratch.dupe(u8, cells[2]),
        .role = try role(cells[3]),
    };
}

pub fn member(scratch: Allocator, cells: [5][]const u8) Error!access.Member {
    return .{
        .user = try id(cells[0]),
        .login = try scratch.dupe(u8, cells[1]),
        .name = try scratch.dupe(u8, cells[2]),
        .role = try role(cells[3]),
        .me = flag(cells[4]),
    };
}

pub fn invited(scratch: Allocator, cells: [4][]const u8) Error!access.Pending {
    return .{
        .id = try id(cells[0]),
        .login = try scratch.dupe(u8, cells[1]),
        .role = try role(cells[2]),
        .sent = try cell_text.day(cells[3]),
    };
}
