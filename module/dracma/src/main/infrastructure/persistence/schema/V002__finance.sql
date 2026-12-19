-- The schema `finance`: the ledgers and everything in them. The ledger is the wall: every table has cod_ledger, the
-- keys that point at another row carry it too (a leg can only move an account of its own ledger), and the policies show
-- a row only to the members of its ledger: readers see, editors and owners write. Members come in only by an invitation
-- the invited user accepts; the functions below are the only way to change who is in a ledger.

create schema if not exists finance;
grant usage on schema finance to dracma_user;

-- A ledger: the books one or more users share. dat_closed_until: the last day of the month closed, up to which no
-- transaction is written, rewritten or removed; null, open.
create table finance.ledger (
    id_ledger        uuid        primary key default gen_random_uuid(),
    txt_name         varchar(60) not null,
    dat_closed_until date,
    tms_created_at   timestamptz not null default now(),
    tms_updated_at   timestamptz not null default now()
);

-- Who is in a ledger, and as what: OWNER (everything, and who is in), EDITOR (reads and writes), READER (reads).
create table finance.ledger_member (
    cod_ledger     uuid        not null references finance.ledger (id_ledger) on delete cascade,
    cod_user       uuid        not null references app.app_user (id_user) on delete cascade,
    txt_role       varchar(10) not null check (txt_role in ('OWNER', 'EDITOR', 'READER')),
    tms_created_at timestamptz not null default now(),
    primary key (cod_ledger, cod_user)
);

create index ix_ledger_member_user on finance.ledger_member (cod_user);

-- An invitation of an owner to another user: PENDING until the invited user answers (ACCEPTED, DECLINED) or the owner
-- takes it back (REVOKED). At most one pending per user and ledger.
create table finance.ledger_invite (
    id_invite       uuid        primary key default gen_random_uuid(),
    cod_ledger      uuid        not null references finance.ledger (id_ledger) on delete cascade,
    cod_user        uuid        not null references app.app_user (id_user) on delete cascade,
    cod_invited_by  uuid        not null references app.app_user (id_user) on delete cascade,
    txt_role        varchar(10) not null check (txt_role in ('EDITOR', 'READER')),
    txt_status      varchar(10) not null default 'PENDING' check (txt_status in ('PENDING', 'ACCEPTED', 'DECLINED', 'REVOKED')),
    tms_created_at  timestamptz not null default now(),
    tms_answered_at timestamptz
);

create unique index uq_ledger_invite_pending on finance.ledger_invite (cod_ledger, cod_user) where txt_status = 'PENDING';
create index ix_ledger_invite_user on finance.ledger_invite (cod_user);

-- The ledgers the user of the session reads, writes and owns: the policies ask `cod_ledger in (select ...)`, which the
-- planner runs once per statement.

create function finance.readable_ledgers() returns setof uuid
    language sql stable security definer
    set search_path = pg_catalog, pg_temp
as $$
    select cod_ledger from finance.ledger_member where cod_user = app.current_user_id()
$$;

create function finance.writable_ledgers() returns setof uuid
    language sql stable security definer
    set search_path = pg_catalog, pg_temp
as $$
    select cod_ledger from finance.ledger_member
    where cod_user = app.current_user_id() and txt_role in ('OWNER', 'EDITOR')
$$;

create function finance.owned_ledgers() returns setof uuid
    language sql stable security definer
    set search_path = pg_catalog, pg_temp
as $$
    select cod_ledger from finance.ledger_member
    where cod_user = app.current_user_id() and txt_role = 'OWNER'
$$;

-- The accounts. txt_type: the types of the Java dracma (account_type), of which ASSET, LIABILITY, EQUITY, INCOME and
-- EXPENSE are the roots, one of each per ledger, made with it.
create table finance.account (
    cod_ledger         uuid        not null references finance.ledger (id_ledger) on delete cascade,
    id_account         uuid        primary key,
    num_sequence       bigint      not null,
    cod_parent         uuid,
    txt_name           varchar(60) not null,
    txt_type           varchar(20) not null check (txt_type in
        ('BANK', 'CASH', 'CREDIT', 'BROKER', 'ASSET', 'LIABILITY', 'EQUITY', 'EXPENSE', 'INCOME')),
    flg_opening_equity numeric(1)  default 0 not null check (flg_opening_equity in (0, 1)),
    num_closing_day    numeric(2),
    num_due_day        numeric(2),
    flg_inactive       numeric(1)  default 0 not null check (flg_inactive in (0, 1)),
    tms_created_at     timestamptz not null default now(),
    tms_updated_at     timestamptz not null default now(),
    constraint uq_account_sequence unique (cod_ledger, num_sequence),
    constraint uq_account_ledger unique (cod_ledger, id_account),
    constraint fk_account_parent foreign key (cod_ledger, cod_parent) references finance.account (cod_ledger, id_account)
);

-- A transaction: what its legs share (see the Java dracma, V1__account.sql, for the rules of installments and reversals).
create table finance.transaction (
    cod_ledger            uuid         not null references finance.ledger (id_ledger) on delete cascade,
    id_transaction        uuid         primary key,
    num_installment_total numeric(3)   not null check (num_installment_total >= 1),
    dat_posted_on         date         not null,
    txt_name              varchar(80),
    txt_description       varchar(80),
    txt_note              varchar(500),
    tms_created_at        timestamptz  not null default now(),
    tms_updated_at        timestamptz  not null default now(),
    constraint ck_transaction_text check (txt_name is not null or txt_description is not null),
    constraint uq_transaction_ledger unique (cod_ledger, id_transaction)
);

create index ix_transaction_posted_on on finance.transaction (cod_ledger, dat_posted_on);

-- The projects, their groups and their items.
create table finance.project (
    cod_ledger     uuid        not null references finance.ledger (id_ledger) on delete cascade,
    id_project     uuid        primary key,
    txt_name       varchar(60) not null,
    dat_archived   date,
    tms_created_at timestamptz not null default now(),
    tms_updated_at timestamptz not null default now(),
    constraint uq_project_name unique (cod_ledger, txt_name),
    constraint uq_project_ledger unique (cod_ledger, id_project)
);

create table finance.project_group (
    cod_ledger     uuid        not null references finance.ledger (id_ledger) on delete cascade,
    id_group       uuid        primary key,
    txt_name       varchar(60) not null,
    tms_created_at timestamptz not null default now(),
    tms_updated_at timestamptz not null default now(),
    constraint uq_project_group_name unique (cod_ledger, txt_name),
    constraint uq_project_group_ledger unique (cod_ledger, id_group)
);

create table finance.project_group_member (
    cod_ledger     uuid        not null,
    cod_project    uuid        primary key,
    cod_group      uuid        not null,
    tms_created_at timestamptz not null default now(),
    constraint fk_member_project foreign key (cod_ledger, cod_project)
        references finance.project (cod_ledger, id_project) on delete cascade,
    constraint fk_member_group foreign key (cod_ledger, cod_group)
        references finance.project_group (cod_ledger, id_group) on delete cascade
);

create index ix_project_group_member_group on finance.project_group_member (cod_group);

create table finance.project_item (
    cod_ledger      uuid           not null,
    id_item         uuid           primary key,
    cod_project     uuid           not null,
    cod_account     uuid           not null,
    txt_description varchar(80)    not null,
    dec_amount      numeric(12, 2) not null check (dec_amount > 0),
    tms_created_at  timestamptz    not null default now(),
    tms_updated_at  timestamptz    not null default now(),
    constraint uq_project_item_ledger unique (cod_ledger, id_item),
    constraint fk_item_project foreign key (cod_ledger, cod_project)
        references finance.project (cod_ledger, id_project) on delete cascade,
    constraint fk_item_account foreign key (cod_ledger, cod_account)
        references finance.account (cod_ledger, id_account) on delete cascade
);

create index ix_project_item_project on finance.project_item (cod_project);

-- A leg of a transaction (the rules are those of the Java dracma). cod_item: the item of a project the leg is on; removing
-- the item takes the leg out of the project, and the leg stays.
create table finance.transaction_split (
    cod_ledger          uuid           not null,
    id_split            uuid           primary key,
    cod_transaction     uuid           not null,
    cod_account         uuid           not null,
    num_split           numeric(3)     not null,
    dec_amount          numeric(12, 2) not null,
    num_installment     numeric(3)     check (num_installment >= 1),
    dat_installment_due date,
    flg_realized        numeric(1)     default 1 not null check (flg_realized in (0, 1)),
    flg_reversal        numeric(1)     default 0 not null check (flg_reversal in (0, 1, 2)),
    txt_memo            varchar(80),
    cod_item            uuid,
    tms_created_at      timestamptz    not null default now(),
    tms_updated_at      timestamptz    not null default now(),
    constraint uq_transaction_split unique (cod_transaction, num_split),
    constraint uq_transaction_split_installment
        unique (cod_transaction, num_installment, cod_account, flg_reversal, txt_memo, cod_item),
    constraint ck_transaction_split_installment check (
        (flg_reversal = 1 and dat_installment_due is not null)
        or (flg_reversal = 2 and num_installment is null and dat_installment_due is not null)
        or (flg_reversal = 0 and (num_installment is null) = (dat_installment_due is null))),
    constraint fk_split_transaction foreign key (cod_ledger, cod_transaction)
        references finance.transaction (cod_ledger, id_transaction) on delete cascade,
    constraint fk_split_account foreign key (cod_ledger, cod_account)
        references finance.account (cod_ledger, id_account),
    constraint fk_split_item foreign key (cod_ledger, cod_item)
        references finance.project_item (cod_ledger, id_item) on delete set null (cod_item)
);

create index ix_transaction_split_account on finance.transaction_split (cod_account);
create index ix_transaction_split_item on finance.transaction_split (cod_item);

-- The budget of a year, month by month.
create table finance.budget (
    cod_ledger     uuid        not null references finance.ledger (id_ledger) on delete cascade,
    id_budget      uuid        primary key,
    num_year       numeric(4)  not null,
    tms_created_at timestamptz not null default now(),
    tms_updated_at timestamptz not null default now(),
    constraint uq_budget_year unique (cod_ledger, num_year),
    constraint uq_budget_ledger unique (cod_ledger, id_budget)
);

create table finance.budget_item (
    cod_ledger  uuid           not null,
    cod_budget  uuid           not null,
    cod_account uuid           not null,
    num_month   numeric(2)     not null check (num_month between 1 and 12),
    dec_amount  numeric(12, 2) not null check (dec_amount > 0),
    primary key (cod_budget, cod_account, num_month),
    constraint fk_budget_item_budget foreign key (cod_ledger, cod_budget)
        references finance.budget (cod_ledger, id_budget) on delete cascade,
    constraint fk_budget_item_account foreign key (cod_ledger, cod_account)
        references finance.account (cod_ledger, id_account) on delete cascade
);

-- A rule of category of the import: the line whose name starts with txt_prefix goes to cod_account.
create table finance.category_rule (
    cod_ledger     uuid        not null,
    id_rule        uuid        primary key,
    txt_prefix     varchar(80) not null,
    cod_account    uuid        not null,
    num_uses       numeric(9)  not null default 0 check (num_uses >= 0),
    tms_created_at timestamptz not null default now(),
    tms_updated_at timestamptz not null default now(),
    constraint uq_category_rule_prefix unique (cod_ledger, txt_prefix),
    constraint fk_rule_account foreign key (cod_ledger, cod_account)
        references finance.account (cod_ledger, id_account) on delete cascade
);

-- The wall: each table of the ledger shows its rows to the members and lets editors and owners write them.
do $$
declare
    data text;
begin
    foreach data in array array['account', 'transaction', 'transaction_split', 'project', 'project_group',
        'project_group_member', 'project_item', 'budget', 'budget_item', 'category_rule'] loop
        execute format('alter table finance.%I enable row level security', data);
        execute format('create policy members_read on finance.%I for select to dracma_user '
            'using (cod_ledger in (select finance.readable_ledgers()))', data);
        execute format('create policy members_write on finance.%I for all to dracma_user '
            'using (cod_ledger in (select finance.writable_ledgers())) '
            'with check (cod_ledger in (select finance.writable_ledgers()))', data);
        execute format('grant select, insert, update, delete on finance.%I to dracma_user', data);
    end loop;
end
$$;

-- The ledger: its members see it, editors rename it and close months, only the functions make or remove one.
alter table finance.ledger enable row level security;
create policy members_read on finance.ledger for select to dracma_user
    using (id_ledger in (select finance.readable_ledgers()));
create policy editors_write on finance.ledger for update to dracma_user
    using (id_ledger in (select finance.writable_ledgers()))
    with check (id_ledger in (select finance.writable_ledgers()));
grant select, update (txt_name, dat_closed_until, tms_updated_at) on finance.ledger to dracma_user;

-- Who is in: the members of a ledger see each other; only the functions change it.
alter table finance.ledger_member enable row level security;
create policy members_read on finance.ledger_member for select to dracma_user
    using (cod_ledger in (select finance.readable_ledgers()));
grant select on finance.ledger_member to dracma_user;

-- The invitations: the invited user and the owners of the ledger see them; only the functions change them.
alter table finance.ledger_invite enable row level security;
create policy invited_read on finance.ledger_invite for select to dracma_user
    using (cod_user = (select app.current_user_id()) or cod_ledger in (select finance.owned_ledgers()));
grant select on finance.ledger_invite to dracma_user;

-- A new ledger of the user of the session, with its five roots; the user is its owner.
create function finance.create_ledger(p_name text) returns uuid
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
    insert into finance.ledger (txt_name) values (p_name) returning id_ledger into made;
    insert into finance.ledger_member (cod_ledger, cod_user, txt_role) values (made, me, 'OWNER');
    insert into finance.account (cod_ledger, id_account, num_sequence, txt_name, txt_type)
    select made, gen_random_uuid(), root.num_order, root.txt_type, root.txt_type
    from (values (1, 'ASSET'), (2, 'LIABILITY'), (3, 'EQUITY'), (4, 'INCOME'), (5, 'EXPENSE')) as root (num_order, txt_type);
    return made;
end
$$;

-- An owner invites the user of `p_login` as EDITOR or READER.
create function finance.invite(p_ledger uuid, p_login name, p_role text) returns uuid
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
    select id_user into guest from app.app_user where txt_login = p_login;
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

-- The invited user accepts (and becomes a member) or declines.
create function finance.answer_invite(p_invite uuid, p_accept boolean) returns void
    language plpgsql volatile security definer
    set search_path = pg_catalog, pg_temp
as $$
declare
    found finance.ledger_invite;
begin
    select * into found from finance.ledger_invite
    where id_invite = p_invite and cod_user = app.current_user_id() and txt_status = 'PENDING'
    for update;
    if found.id_invite is null then
        raise exception 'no such invitation' using errcode = 'P0002';
    end if;
    update finance.ledger_invite
    set txt_status = case when p_accept then 'ACCEPTED' else 'DECLINED' end, tms_answered_at = now()
    where id_invite = p_invite;
    if p_accept then
        insert into finance.ledger_member (cod_ledger, cod_user, txt_role) values (found.cod_ledger, found.cod_user, found.txt_role);
    end if;
end
$$;

-- An owner takes back an invitation not yet answered.
create function finance.revoke_invite(p_invite uuid) returns void
    language plpgsql volatile security definer
    set search_path = pg_catalog, pg_temp
as $$
begin
    update finance.ledger_invite set txt_status = 'REVOKED', tms_answered_at = now()
    where id_invite = p_invite and txt_status = 'PENDING' and cod_ledger in (select finance.owned_ledgers());
    if not found then
        raise exception 'no such invitation' using errcode = 'P0002';
    end if;
end
$$;

-- An owner takes a member out; a member who is no owner leaves. An owner never leaves: the ledger is removed instead.
create function finance.remove_member(p_ledger uuid, p_user uuid) returns void
    language plpgsql volatile security definer
    set search_path = pg_catalog, pg_temp
as $$
declare
    me uuid := app.current_user_id();
begin
    if p_user <> me and not (p_ledger in (select finance.owned_ledgers())) then
        raise exception 'only an owner removes a member' using errcode = '42501';
    end if;
    delete from finance.ledger_member where cod_ledger = p_ledger and cod_user = p_user and txt_role <> 'OWNER';
    if not found then
        raise exception 'no such member' using errcode = 'P0002';
    end if;
end
$$;

-- An owner removes the ledger and everything in it.
create function finance.remove_ledger(p_ledger uuid) returns void
    language plpgsql volatile security definer
    set search_path = pg_catalog, pg_temp
as $$
begin
    delete from finance.ledger where id_ledger = p_ledger and id_ledger in (select finance.owned_ledgers());
    if not found then
        raise exception 'only an owner removes a ledger' using errcode = '42501';
    end if;
end
$$;

do $$
declare
    routine text;
begin
    foreach routine in array array['finance.readable_ledgers()', 'finance.writable_ledgers()', 'finance.owned_ledgers()',
        'finance.create_ledger(text)', 'finance.invite(uuid, name, text)', 'finance.answer_invite(uuid, boolean)',
        'finance.revoke_invite(uuid)', 'finance.remove_member(uuid, uuid)', 'finance.remove_ledger(uuid)'] loop
        execute format('revoke all on function %s from public', routine);
        execute format('grant execute on function %s to dracma_user', routine);
    end loop;
end
$$;
