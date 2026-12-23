-- The login of a user is its CPF (decision of the owner, 23/12/2026): only its 11 digits, the dots and the dash are
-- for the screens. In the standalone mode it is also the name of the role of PostgreSQL the user logs in as. There were
-- no users before it, so nothing is converted: a row that is no CPF stops the migration.

drop policy own on app.app_user;
drop policy own_name on app.app_user;

alter table app.app_user rename column txt_login to txt_cpf;
alter table app.app_user alter column txt_cpf type varchar(11);
alter table app.app_user rename constraint uq_app_user_login to uq_app_user_cpf;
alter table app.app_user add constraint ck_app_user_cpf check (txt_cpf ~ '^[0-9]{11}$');

create policy own on app.app_user for select to dracma_user using (txt_cpf = session_user);
create policy own_name on app.app_user for update to dracma_user
    using (txt_cpf = session_user) with check (txt_cpf = session_user);

-- The user of the session: null for a role that is no user (the owner).
create or replace function app.current_user_id() returns uuid
    language sql stable security definer
    set search_path = pg_catalog, pg_temp
as $$
    select id_user from app.app_user where txt_cpf = session_user
$$;

-- The id of the user of the CPF `p_cpf`, to be invited to a ledger; null when there is none.
drop function app.find_user(name);
create function app.find_user(p_cpf varchar) returns uuid
    language sql stable security definer
    set search_path = pg_catalog, pg_temp
as $$
    select id_user from app.app_user where txt_cpf = p_cpf and app.current_user_id() is not null
$$;

-- An owner invites the user of the CPF `p_cpf` as EDITOR or READER.
drop function finance.invite(uuid, name, text);
create function finance.invite(p_ledger uuid, p_cpf varchar, p_role text) returns uuid
    language plpgsql volatile security definer
    set search_path = pg_catalog, pg_temp
as $$
declare
    me uuid := app.current_user_id();
    guest uuid;
    made uuid;
begin
    if not (p_ledger in (select finance.owned_ledgers())) then
        raise exception 'only an owner invites' using errcode = '42501';
    end if;
    select id_user into guest from app.app_user where txt_cpf = p_cpf;
    if guest is null then
        raise exception 'no such user' using errcode = 'P0002';
    end if;
    if exists (select from finance.ledger_member where cod_ledger = p_ledger and cod_user = guest) then
        raise exception 'already a member' using errcode = '23505';
    end if;
    insert into finance.ledger_invite (cod_ledger, cod_user, cod_invited_by, txt_role)
    values (p_ledger, guest, me, p_role) returning id_invite into made;
    return made;
end
$$;

-- The members of a ledger the user of the session is in.
drop function finance.ledger_members(uuid);
create function finance.ledger_members(p_ledger uuid)
    returns table (id_user uuid, txt_cpf varchar, txt_name varchar, txt_role varchar)
    language sql stable security definer
    set search_path = pg_catalog, pg_temp
as $$
    select u.id_user, u.txt_cpf, u.txt_name, m.txt_role
    from finance.ledger_member m
    join app.app_user u on u.id_user = m.cod_user
    where m.cod_ledger = p_ledger and p_ledger in (select finance.readable_ledgers())
    order by case m.txt_role when 'OWNER' then 0 when 'EDITOR' then 1 else 2 end, u.txt_name
$$;

-- The invitations of a ledger the user of the session owns that wait for an answer.
drop function finance.ledger_invites(uuid);
create function finance.ledger_invites(p_ledger uuid)
    returns table (id_invite uuid, txt_cpf varchar, txt_role varchar, dat_sent date)
    language sql stable security definer
    set search_path = pg_catalog, pg_temp
as $$
    select i.id_invite, u.txt_cpf, i.txt_role, i.tms_created_at::date
    from finance.ledger_invite i
    join app.app_user u on u.id_user = i.cod_user
    where i.cod_ledger = p_ledger and i.txt_status = 'PENDING' and p_ledger in (select finance.owned_ledgers())
    order by i.tms_created_at
$$;

do $$
declare
    routine text;
begin
    foreach routine in array array['app.find_user(varchar)', 'finance.invite(uuid, varchar, text)',
        'finance.ledger_members(uuid)', 'finance.ledger_invites(uuid)'] loop
        execute format('revoke all on function %s from public', routine);
        execute format('grant execute on function %s to dracma_user', routine);
    end loop;
end
$$;
