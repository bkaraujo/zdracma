-- What the screens of access read across the wall: the names of the other members, of who invited, and of the ledger
-- an invitation is for. The policies hide the rows of app_user of the others and the ledgers one is not in yet, so
-- these functions show only what the user of the session may know: of its own invitations, of the ledgers it is in.

-- The invitations to the user of the session that wait for an answer: the ledger and who invited.
create function finance.my_invitations()
    returns table (id_invite uuid, txt_ledger varchar, txt_from varchar, txt_role varchar)
    language sql stable security definer
    set search_path = pg_catalog, pg_temp
as $$
    select i.id_invite, l.txt_name, u.txt_name, i.txt_role
    from finance.ledger_invite i
    join finance.ledger l on l.id_ledger = i.cod_ledger
    join app.app_user u on u.id_user = i.cod_invited_by
    where i.cod_user = app.current_user_id() and i.txt_status = 'PENDING'
    order by i.tms_created_at
$$;

-- The members of a ledger the user of the session is in.
create function finance.ledger_members(p_ledger uuid)
    returns table (id_user uuid, txt_login name, txt_name varchar, txt_role varchar)
    language sql stable security definer
    set search_path = pg_catalog, pg_temp
as $$
    select u.id_user, u.txt_login, u.txt_name, m.txt_role
    from finance.ledger_member m
    join app.app_user u on u.id_user = m.cod_user
    where m.cod_ledger = p_ledger and p_ledger in (select finance.readable_ledgers())
    order by case m.txt_role when 'OWNER' then 0 when 'EDITOR' then 1 else 2 end, u.txt_name
$$;

-- The invitations of a ledger the user of the session owns that wait for an answer.
create function finance.ledger_invites(p_ledger uuid)
    returns table (id_invite uuid, txt_login name, txt_role varchar, dat_sent date)
    language sql stable security definer
    set search_path = pg_catalog, pg_temp
as $$
    select i.id_invite, u.txt_login, i.txt_role, i.tms_created_at::date
    from finance.ledger_invite i
    join app.app_user u on u.id_user = i.cod_user
    where i.cod_ledger = p_ledger and i.txt_status = 'PENDING' and p_ledger in (select finance.owned_ledgers())
    order by i.tms_created_at
$$;

do $$
declare
    routine text;
begin
    foreach routine in array array['finance.my_invitations()', 'finance.ledger_members(uuid)', 'finance.ledger_invites(uuid)'] loop
        execute format('revoke all on function %s from public', routine);
        execute format('grant execute on function %s to dracma_user', routine);
    end loop;
end
$$;
