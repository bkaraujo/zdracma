//! The types of `persistence/server_access_directory`. The functions are in the other files of the directory; a type
//! names the ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const access = @import("application/access.zig");
const concurrency = @import("commons/concurrency.zig");
const persistence = @import("commons/persistence.zig");
const pg = persistence.postgresql;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const keeping = @import("infrastructure/persistence/server_access_directory/keeping.zig");
const server_access_directory = @import("infrastructure/persistence/server_access_directory/server_access_directory.zig");

/// The longest PHC string of an argon2id hash.
pub const hash_max = 128;

/// The connection of the transaction of the request: taken from the pool at the first statement, given back by `release`
/// (which ends a transaction that only read) or by the end of the request.
pub const Link = struct {
    context: *anyopaque,
    acquire_fn: *const fn (*anyopaque) anyerror!*persistence.Connection,
    release_fn: *const fn (*anyopaque) void,

    pub const acquire = keeping.acquire;
    pub const release = keeping.release;
};

/// The adapter for one request: its connection comes from `link`, and `me` is who asks.
pub const ServerAccessDirectory = struct {
    gpa: Allocator,
    io: std.Io,
    link: Link,
    /// How many work a hash out at once: each takes a thread and 19 MiB. None, all that come.
    gate: ?*concurrency.Gate = null,
    /// The database where a user with no hash signs in as its role (the user and the password are of who asks); none, it
    /// does not sign in.
    roles: ?pg.Options = null,
    /// The user of the session; null before it signs in (Entrar, Criar usuário).
    me: ?Id = null,
    /// The ledger of the route, for what has none of its own (revoke an invitation).
    ledger: ?Id = null,
    /// The login and the name of who signed in, for the session.
    login: [access.login_max]u8 = undefined,
    login_len: usize = 0,
    name: [4 * access.name_max]u8 = undefined,
    name_len: usize = 0,

    /// `hash` is null for a user with no password of the server.
    pub const Stored = struct { user: Id, hash: ?[]const u8 };

    pub const directory = server_access_directory.directory;
    pub const user = server_access_directory.user;
    pub const asRole = server_access_directory.asRole;
    pub const keepHash = server_access_directory.keepHash;
    pub const enter = server_access_directory.enter;
    pub const leave = server_access_directory.leave;
    pub const stored = server_access_directory.stored;
    pub const call = server_access_directory.call;
    pub const single = server_access_directory.single;
    pub const list = server_access_directory.list;
};

/// How `app.server_setting` names the pause between reloads.
pub const reload_pause_setting = "reload_pause_s";

/// The SQL of the server: `$me` is always the user of the session, never something the client sends.
pub const sql = struct {
    pub const setting = "select num_value from app.server_setting where txt_name = $1";
    pub const keep_setting =
        \\insert into app.server_setting (txt_name, num_value) values ($1, $2)
        \\on conflict (txt_name) do update set num_value = excluded.num_value
    ;
    pub const find_user = "select id_user, txt_name, txt_password from app.app_user where txt_cpf = $1";
    pub const settings = "select txt_name, txt_value from app.user_preference where cod_user = $1 order by txt_name";
    pub const keep_preference =
        \\insert into app.user_preference (cod_user, txt_name, txt_value) values ($1, $2, $3)
        \\on conflict (cod_user, txt_name) do update set txt_value = excluded.txt_value, tms_updated_at = now()
    ;
    pub const block_user = "update app.app_user set txt_password = null where txt_cpf = $1";
    /// Only over none: a hash kept meanwhile stays.
    pub const keep_hash = "update app.app_user set txt_password = $2 where txt_cpf = $1 and txt_password is null";
    pub const keep_admin =
        \\insert into app.app_user (txt_cpf, txt_name, txt_password) values ($1, 'Administrador', $2)
        \\on conflict (txt_cpf) do update set txt_password = excluded.txt_password
    ;
    pub const keep_code =
        \\insert into app.signup_code (txt_cpf, txt_hash, tms_expires)
        \\values ($1, $2, now() + make_interval(secs => $3::integer))
        \\on conflict (txt_cpf) do update set txt_hash = excluded.txt_hash, tms_expires = excluded.tms_expires
    ;
    pub const use_code =
        \\delete from app.signup_code where txt_cpf = $1 and txt_hash = $2 and tms_expires > now() returning txt_cpf
    ;
    pub const create_user = "insert into app.app_user (txt_cpf, txt_name, txt_password) values ($1, $2, $3)";
    pub const ledgers =
        \\select l.id_ledger, l.txt_name, m.txt_role,
        \\    (select count(*) from finance.ledger_member o where o.cod_ledger = l.id_ledger)
        \\from finance.ledger l
        \\join finance.ledger_member m on m.cod_ledger = l.id_ledger and m.cod_user = $1
        \\order by l.txt_name, l.id_ledger
    ;
    pub const invitations =
        \\select i.id_invite, l.txt_name, u.txt_name, i.txt_role
        \\from finance.ledger_invite i
        \\join finance.ledger l on l.id_ledger = i.cod_ledger
        \\join app.app_user u on u.id_user = i.cod_invited_by
        \\where i.cod_user = $1 and i.txt_status = 'PENDING'
        \\order by i.tms_created_at
    ;
    pub const members =
        \\select u.id_user, u.txt_cpf, u.txt_name, m.txt_role, u.id_user = $2
        \\from finance.ledger_member m
        \\join app.app_user u on u.id_user = m.cod_user
        \\where m.cod_ledger = $1
        \\    and exists (select from finance.ledger_member me where me.cod_ledger = $1 and me.cod_user = $2)
        \\order by case m.txt_role when 'OWNER' then 0 when 'EDITOR' then 1 else 2 end, u.txt_name
    ;
    pub const pending =
        \\select i.id_invite, u.txt_cpf, i.txt_role, i.tms_created_at::date
        \\from finance.ledger_invite i
        \\join app.app_user u on u.id_user = i.cod_user
        \\where i.cod_ledger = $1 and i.txt_status = 'PENDING' and exists (select from finance.ledger_member me
        \\    where me.cod_ledger = $1 and me.cod_user = $2 and me.txt_role = 'OWNER')
        \\order by i.tms_created_at
    ;
    pub const create_ledger = "insert into finance.ledger (txt_name) values ($1) returning id_ledger";
    pub const add_owner = "insert into finance.ledger_member (cod_ledger, cod_user, txt_role) values ($1, $2, 'OWNER')";
    pub const add_roots =
        \\insert into finance.account (cod_ledger, id_account, num_sequence, txt_name, txt_type)
        \\select $1, gen_random_uuid(), root.num_order, root.txt_type, root.txt_type
        \\from (values (1, 'ASSET'), (2, 'LIABILITY'), (3, 'EQUITY'), (4, 'INCOME'), (5, 'EXPENSE')) as root (num_order, txt_type)
    ;
    /// Answers the invitation of the user; its ledger, or no row when it is no pending invitation of the user.
    pub const answer =
        \\update finance.ledger_invite
        \\set txt_status = case when $3::boolean then 'ACCEPTED' else 'DECLINED' end, tms_answered_at = now()
        \\where id_invite = $1 and cod_user = $2 and txt_status = 'PENDING'
        \\returning cod_ledger
    ;
    pub const join =
        \\insert into finance.ledger_member (cod_ledger, cod_user, txt_role)
        \\select cod_ledger, cod_user, txt_role from finance.ledger_invite where id_invite = $1 and cod_ledger = $2
    ;
    pub const find_guest = "select id_user from app.app_user where txt_cpf = $1";
    pub const is_member = "select cod_user from finance.ledger_member where cod_ledger = $1 and cod_user = $2";
    /// Only an owner of the ledger invites: no row otherwise.
    pub const invite =
        \\insert into finance.ledger_invite (cod_ledger, cod_user, cod_invited_by, txt_role)
        \\select $1, $2, $3, $4
        \\where exists (select from finance.ledger_member where cod_ledger = $1 and cod_user = $3 and txt_role = 'OWNER')
        \\returning id_invite
    ;
    pub const revoke =
        \\update finance.ledger_invite set txt_status = 'REVOKED', tms_answered_at = now()
        \\where id_invite = $1 and cod_ledger = $2 and txt_status = 'PENDING'
        \\    and exists (select from finance.ledger_member where cod_ledger = $2 and cod_user = $3 and txt_role = 'OWNER')
        \\returning id_invite
    ;
    /// An owner takes a member out; a member who is no owner leaves; an owner never leaves.
    pub const remove_member =
        \\delete from finance.ledger_member
        \\where cod_ledger = $1 and cod_user = $2 and txt_role <> 'OWNER' and ($2 = $3
        \\    or exists (select from finance.ledger_member o where o.cod_ledger = $1 and o.cod_user = $3 and o.txt_role = 'OWNER'))
        \\returning cod_user
    ;
    /// An owner or an editor renames.
    pub const rename =
        \\update finance.ledger set txt_name = $2, tms_updated_at = now()
        \\where id_ledger = $1 and exists (select from finance.ledger_member
        \\    where cod_ledger = $1 and cod_user = $3 and txt_role in ('OWNER', 'EDITOR'))
        \\returning id_ledger
    ;
    /// The ledger, if the user owns it, its row held first: who changes it holds that row before its legs, and removing in
    /// the other order would end in a deadlock.
    pub const owned =
        \\select l.id_ledger from finance.ledger l
        \\join finance.ledger_member m on m.cod_ledger = l.id_ledger and m.cod_user = $2 and m.txt_role = 'OWNER'
        \\where l.id_ledger = $1
        \\for update of l
    ;
    pub const remove_legs = "delete from finance.transaction_split where cod_ledger = $1";
    pub const remove_ledger = "delete from finance.ledger where id_ledger = $1";
    /// The role of the user in the ledger, for the guard of the routes; no row when it is not in it.
    pub const role_of = "select txt_role from finance.ledger_member where cod_ledger = $1 and cod_user = $2";
};
