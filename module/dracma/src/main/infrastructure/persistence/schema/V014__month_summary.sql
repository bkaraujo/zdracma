-- The summary by month of each account, for the screens to read it and not the transactions: one row per ledger, account and
-- month, with what it moved and what it held at the end of it; and the day each leg counts kept in the leg, so that the
-- transactions of a period are found by an index.

-- The day a leg counts (`Transaction.effective`): the day it is due; without one, that of the transaction, moved by its
-- installment. Kept by the trigger below, whoever writes the leg; a transaction that changes day has its legs written again.
alter table finance.transaction_split add column dat_effective date;

update finance.transaction_split s
set dat_effective = coalesce(s.dat_installment_due,
        (t.dat_posted_on + make_interval(months => coalesce(s.num_installment, 1)::int - 1))::date)
from finance.transaction t
where t.cod_ledger = s.cod_ledger and t.id_transaction = s.cod_transaction;

alter table finance.transaction_split alter column dat_effective set not null;

create function finance.split_effective() returns trigger
    language plpgsql
    set search_path = pg_catalog, pg_temp
as $$
begin
    new.dat_effective := coalesce(new.dat_installment_due, (
        select (t.dat_posted_on + make_interval(months => coalesce(new.num_installment, 1)::int - 1))::date
        from finance.transaction t
        where t.cod_ledger = new.cod_ledger and t.id_transaction = new.cod_transaction));
    return new;
end
$$;

create trigger split_effective before insert or update on finance.transaction_split
    for each row execute function finance.split_effective();

create index ix_transaction_split_effective on finance.transaction_split (cod_ledger, dat_effective);
create index ix_transaction_split_reversal on finance.transaction_split (cod_ledger, cod_transaction, num_installment)
    where flg_reversal = 1;

-- All of it comes from the legs, so the table of V012 is made again, not converted.
drop view finance.account_month_sum;
drop table finance.account_month;

-- Only the legs of the account itself: the groups add up those under them as they are read, so moving an account in the
-- tree changes nothing here. A month with nothing has no row: what the account held then is in the last row before it.
create table finance.account_month (
    cod_ledger           uuid           not null,
    cod_account          uuid           not null,
    dat_month            date           not null check (extract(day from dat_month) = 1),
    -- What was realized, and what is only planned.
    dec_incoming         numeric(18, 2) not null check (dec_incoming >= 0),
    dec_outgoing         numeric(18, 2) not null check (dec_outgoing >= 0),
    dec_planned_incoming numeric(18, 2) not null check (dec_planned_incoming >= 0),
    dec_planned_outgoing numeric(18, 2) not null check (dec_planned_outgoing >= 0),
    -- What the installments of purchases bring into the account, the reversed ones aside.
    dec_installments     numeric(18, 2) not null check (dec_installments >= 0),
    -- Incoming less outgoing since the first month: the realized, and with the planned.
    dec_balance          numeric(18, 2) not null,
    dec_balance_planned  numeric(18, 2) not null,
    primary key (cod_ledger, cod_account, dat_month),
    constraint fk_account_month_account foreign key (cod_ledger, cod_account)
        references finance.account (cod_ledger, id_account) on delete cascade
);
create index ix_account_month_month on finance.account_month (cod_ledger, dat_month);

-- The same figures taken from the legs: the one definition of them, for the first load here, for the accounts a change
-- touched and for the recalculation of Administração. The view reads as who asks, so the wall holds.
create view finance.account_month_sum with (security_invoker = true) as
select m.cod_ledger, m.cod_account, m.dat_month, m.dec_incoming, m.dec_outgoing, m.dec_planned_incoming, m.dec_planned_outgoing,
       m.dec_installments,
       (sum(m.dec_incoming - m.dec_outgoing) over w)::numeric(18, 2) as dec_balance,
       (sum(m.dec_incoming - m.dec_outgoing + m.dec_planned_incoming - m.dec_planned_outgoing) over w)::numeric(18, 2)
           as dec_balance_planned
from (
    select s.cod_ledger,
           s.cod_account,
           date_trunc('month', s.dat_effective::timestamp)::date as dat_month,
           coalesce(sum(s.dec_amount) filter (where s.flg_realized = 1 and s.dec_amount > 0), 0)::numeric(18, 2) as dec_incoming,
           coalesce(-sum(s.dec_amount) filter (where s.flg_realized = 1 and s.dec_amount < 0), 0)::numeric(18, 2) as dec_outgoing,
           coalesce(sum(s.dec_amount) filter (where s.flg_realized = 0 and s.dec_amount > 0), 0)::numeric(18, 2)
               as dec_planned_incoming,
           coalesce(-sum(s.dec_amount) filter (where s.flg_realized = 0 and s.dec_amount < 0), 0)::numeric(18, 2)
               as dec_planned_outgoing,
           coalesce(sum(s.dec_amount) filter (where s.dec_amount > 0 and s.flg_reversal = 0 and s.num_installment is not null
               and t.num_installment_total > 1 and r.cod_transaction is null), 0)::numeric(18, 2) as dec_installments
    from finance.transaction_split s
    join finance.transaction t on t.cod_ledger = s.cod_ledger and t.id_transaction = s.cod_transaction
    left join (
        select distinct cod_ledger, cod_transaction, num_installment from finance.transaction_split where flg_reversal = 1
    ) r on r.cod_ledger = s.cod_ledger and r.cod_transaction = s.cod_transaction and r.num_installment = s.num_installment
    group by 1, 2, 3
) m
window w as (partition by m.cod_ledger, m.cod_account order by m.dat_month);

insert into finance.account_month select * from finance.account_month_sum;

-- The wall, as the other tables of the ledger (V002).
alter table finance.account_month enable row level security;
create policy members_read on finance.account_month for select to dracma_user
    using (cod_ledger in (select finance.readable_ledgers()));
create policy members_write on finance.account_month for all to dracma_user
    using (cod_ledger in (select finance.writable_ledgers()))
    with check (cod_ledger in (select finance.writable_ledgers()));
grant select, insert, update, delete on finance.account_month to dracma_user;
grant select on finance.account_month_sum to dracma_user;

-- The import of the Java, as V012 left it, into the columns there are now.
create or replace function finance.import_legacy(p_name text) returns uuid
    language plpgsql volatile security definer
    set search_path = pg_catalog, pg_temp
as $$
declare
    made uuid := finance.import_legacy_rows(p_name);
begin
    insert into finance.account_month select * from finance.account_month_sum where cod_ledger = made;
    return made;
end
$$;
