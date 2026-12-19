-- The data of the Java dracma (the schema public, one ledger) become, once, a ledger of the first user that signs in:
-- its owner. app.legacy_import keeps that it was done (and by whom), so it never happens twice; a database with no data
-- of the Java marks it done with no ledger. Nothing in public changes.

create table app.legacy_import (
    flg_done       boolean     primary key default true check (flg_done),
    cod_ledger     uuid,
    cod_user       uuid        not null,
    tms_created_at timestamptz not null default now()
);

-- Called by the user of the session right after it signs in: the id of the ledger made of the data of the Java, or
-- null when they were imported already, or there are none.
create function finance.import_legacy(p_name text) returns uuid
    language plpgsql volatile security definer
    set search_path = pg_catalog, pg_temp
as $$
declare
    me uuid := app.current_user_id();
    made uuid;
begin
    if me is null then
        raise exception 'not a user' using errcode = '42501';
    end if;
    if exists (select 1 from app.legacy_import) then
        return null;
    end if;
    lock table app.legacy_import in exclusive mode;
    if exists (select 1 from app.legacy_import) then
        return null;
    end if;
    -- Apart: an expression is planned whole, so it cannot name a table that may not exist.
    if to_regclass('public.account') is null or to_regclass('public.transaction_split') is null then
        insert into app.legacy_import (cod_ledger, cod_user) values (null, me);
        return null;
    end if;
    if not exists (select 1 from public.account) then
        insert into app.legacy_import (cod_ledger, cod_user) values (null, me);
        return null;
    end if;

    insert into finance.ledger (txt_name, dat_closed_until)
    select p_name, (select max(dat_closed_until) from public.ledger)
    returning id_ledger into made;
    insert into finance.ledger_member (cod_ledger, cod_user, txt_role) values (made, me, 'OWNER');
    insert into finance.account (cod_ledger, id_account, num_sequence, cod_parent, txt_name, txt_type, flg_opening_equity,
                                 num_closing_day, num_due_day, flg_inactive, tms_created_at, tms_updated_at)
    select made, id_account::uuid, num_sequence, cod_parent::uuid, txt_name, txt_type, flg_opening_equity, num_closing_day,
           num_due_day, flg_inactive, tms_created_at, tms_updated_at
    from public.account;
    insert into finance.transaction (cod_ledger, id_transaction, num_installment_total, dat_posted_on, txt_name, txt_description,
                                     txt_note, tms_created_at, tms_updated_at)
    select made, id_transaction::uuid, num_installment_total, dat_posted_on, txt_name, txt_description, txt_note, tms_created_at,
           tms_updated_at
    from public.transaction;
    insert into finance.project (cod_ledger, id_project, txt_name, tms_created_at, tms_updated_at)
    select made, id_project::uuid, txt_name, tms_created_at, tms_updated_at from public.project;
    insert into finance.project_group (cod_ledger, id_group, txt_name, tms_created_at, tms_updated_at)
    select made, id_group::uuid, txt_name, tms_created_at, tms_updated_at from public.project_group;
    insert into finance.project_group_member (cod_ledger, cod_project, cod_group, tms_created_at)
    select made, cod_project::uuid, cod_group::uuid, tms_created_at from public.project_group_member;
    insert into finance.project_item (cod_ledger, id_item, cod_project, cod_account, txt_description, dec_amount, tms_created_at,
                                      tms_updated_at)
    select made, id_item::uuid, cod_project::uuid, cod_account::uuid, txt_description, dec_amount, tms_created_at, tms_updated_at
    from public.project_item;
    insert into finance.transaction_split (cod_ledger, id_split, cod_transaction, cod_account, num_split, dec_amount,
                                           num_installment, dat_installment_due, flg_realized, flg_reversal, txt_memo, cod_item,
                                           tms_created_at, tms_updated_at)
    select made, id_split::uuid, cod_transaction::uuid, cod_account::uuid, num_split, dec_amount, num_installment,
           dat_installment_due, flg_realized, flg_reversal, txt_memo, cod_item::uuid, tms_created_at, tms_updated_at
    from public.transaction_split;
    insert into finance.budget (cod_ledger, id_budget, num_year, tms_created_at, tms_updated_at)
    select made, id_budget::uuid, num_year, tms_created_at, tms_updated_at from public.budget;
    insert into finance.budget_item (cod_ledger, cod_budget, cod_account, num_month, dec_amount)
    select made, cod_budget::uuid, cod_account::uuid, num_month, dec_amount from public.budget_item;
    if to_regclass('public.category_rule') is not null then
        insert into finance.category_rule (cod_ledger, id_rule, txt_prefix, cod_account, num_uses, tms_created_at, tms_updated_at)
        select made, id_rule::uuid, txt_prefix, cod_account::uuid, num_uses, tms_created_at, tms_updated_at
        from public.category_rule;
    end if;
    insert into app.legacy_import (cod_ledger, cod_user) values (made, me);
    return made;
end
$$;

revoke all on function finance.import_legacy(text) from public;
grant execute on function finance.import_legacy(text) to dracma_user;

-- A ledger with legs could not be removed: deleting it reaches the legs by two ways (the ledger and the accounts), and the
-- check of the accounts ran before the legs were gone. The legs go first now; the rest goes with the ledger.
create or replace function finance.remove_ledger(p_ledger uuid) returns void
    language plpgsql volatile security definer
    set search_path = pg_catalog, pg_temp
as $$
begin
    if p_ledger not in (select finance.owned_ledgers()) then
        raise exception 'only an owner removes a ledger' using errcode = '42501';
    end if;
    delete from finance.transaction_split where cod_ledger = p_ledger;
    delete from finance.ledger where id_ledger = p_ledger;
end
$$;
