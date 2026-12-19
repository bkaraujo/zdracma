-- The schema `app`: who uses the app and how each one wants it, never financial data. Each user is a role of PostgreSQL
-- that can log in (txt_login), member of `dracma_user`: the database itself knows who is asking (session_user), and the
-- policies below show each one only their own rows. Run by the owner of the database, who must be able to create roles.

-- The role every user is in. It belongs to the cluster: made once, by the first database of `dracma` there. From
-- PostgreSQL 16, only who has the ADMIN option on it can put a new user in it.
do $$
begin
    if not exists (select from pg_catalog.pg_roles where rolname = 'dracma_user') then
        create role dracma_user nologin;
    elsif current_setting('server_version_num')::integer >= 160000
        and not pg_catalog.pg_has_role(current_user, 'dracma_user', 'MEMBER WITH ADMIN OPTION') then
        raise exception 'role dracma_user exists and % cannot grant it', current_user
            using hint = format('as a superuser: grant dracma_user to %I with admin option', current_user);
    end if;
end
$$;

grant usage on schema app to dracma_user;

-- A user: the role it logs in as, and the name the app shows.
create table app.app_user (
    id_user        uuid        primary key default gen_random_uuid(),
    txt_login      name        not null,
    txt_name       varchar(80) not null,
    tms_created_at timestamptz not null default now(),
    constraint uq_app_user_login unique (txt_login)
);

-- The settings of the interface of one user (theme, notices, language): one row per name, the value as text.
create table app.user_preference (
    cod_user       uuid         not null references app.app_user (id_user) on delete cascade,
    txt_name       varchar(40)  not null,
    txt_value      varchar(200) not null,
    tms_updated_at timestamptz  not null default now(),
    primary key (cod_user, txt_name)
);

-- The user of the session: null for a role that is no user (the owner).
create function app.current_user_id() returns uuid
    language sql stable security definer
    set search_path = pg_catalog, pg_temp
as $$
    select id_user from app.app_user where txt_login = session_user
$$;

-- The id of the user that logs in as `p_login`, to be invited to a ledger; null when there is none.
create function app.find_user(p_login name) returns uuid
    language sql stable security definer
    set search_path = pg_catalog, pg_temp
as $$
    select id_user from app.app_user where txt_login = p_login and app.current_user_id() is not null
$$;

revoke all on function app.current_user_id() from public;
revoke all on function app.find_user(name) from public;
grant execute on function app.current_user_id() to dracma_user;
grant execute on function app.find_user(name) to dracma_user;

alter table app.app_user enable row level security;
alter table app.user_preference enable row level security;

create policy own on app.app_user for select to dracma_user using (txt_login = session_user);
create policy own_name on app.app_user for update to dracma_user
    using (txt_login = session_user) with check (txt_login = session_user);
create policy own on app.user_preference for all to dracma_user
    using (cod_user = (select app.current_user_id())) with check (cod_user = (select app.current_user_id()));

grant select, update (txt_name) on app.app_user to dracma_user;
grant select, insert, update, delete on app.user_preference to dracma_user;
