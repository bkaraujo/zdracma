-- What goes into and out of each account by month, kept so that Patrimônio and Evolução need not read every transaction.
-- Only the legs of the account itself: the groups add up those under them as they are read, so moving an account in the
-- tree changes nothing here. Every change of a transaction sums again the months it touched, in its own transaction.
create table finance.account_month (
    cod_ledger   uuid           not null,
    cod_account  uuid           not null,
    dat_month    date           not null check (extract(day from dat_month) = 1),
    flg_realized numeric(1)     not null check (flg_realized in (0, 1)),
    dec_incoming numeric(18, 2) not null check (dec_incoming >= 0),
    dec_outgoing numeric(18, 2) not null check (dec_outgoing >= 0),
    primary key (cod_ledger, cod_account, dat_month, flg_realized),
    constraint fk_account_month_account foreign key (cod_ledger, cod_account)
        references finance.account (cod_ledger, id_account) on delete cascade
);

-- The same sums taken from the legs: the one definition of them, for the first load here, for the months a change
-- touched and for the recalculation of Administração. A leg counts on the day it is due; without one, on the day of the
-- transaction, moved by its installment (`Transaction.effective`). The view reads as who asks, so the wall holds.
create view finance.account_month_sum with (security_invoker = true) as
select s.cod_ledger,
       s.cod_account,
       date_trunc('month', coalesce(s.dat_installment_due::timestamp,
           t.dat_posted_on + make_interval(months => coalesce(s.num_installment, 1)::int - 1)))::date as dat_month,
       s.flg_realized,
       coalesce(sum(s.dec_amount) filter (where s.dec_amount > 0), 0)::numeric(18, 2) as dec_incoming,
       coalesce(-sum(s.dec_amount) filter (where s.dec_amount < 0), 0)::numeric(18, 2) as dec_outgoing
from finance.transaction_split s
join finance.transaction t on t.cod_ledger = s.cod_ledger and t.id_transaction = s.cod_transaction
group by 1, 2, 3, 4;

insert into finance.account_month (cod_ledger, cod_account, dat_month, flg_realized, dec_incoming, dec_outgoing)
select cod_ledger, cod_account, dat_month, flg_realized, dec_incoming, dec_outgoing from finance.account_month_sum;

-- The wall, as the other tables of the ledger (V002).
alter table finance.account_month enable row level security;
create policy members_read on finance.account_month for select to dracma_user
    using (cod_ledger in (select finance.readable_ledgers()));
create policy members_write on finance.account_month for all to dracma_user
    using (cod_ledger in (select finance.writable_ledgers()))
    with check (cod_ledger in (select finance.writable_ledgers()));
grant select, insert, update, delete on finance.account_month to dracma_user;
grant select on finance.account_month_sum to dracma_user;

-- The import of the Java writes its legs by itself (V004), so the totals of the ledger it makes are taken right after it.
alter function finance.import_legacy(text) rename to import_legacy_rows;
revoke all on function finance.import_legacy_rows(text) from public, dracma_user;

create function finance.import_legacy(p_name text) returns uuid
    language plpgsql volatile security definer
    set search_path = pg_catalog, pg_temp
as $$
declare
    made uuid := finance.import_legacy_rows(p_name);
begin
    insert into finance.account_month (cod_ledger, cod_account, dat_month, flg_realized, dec_incoming, dec_outgoing)
    select cod_ledger, cod_account, dat_month, flg_realized, dec_incoming, dec_outgoing
    from finance.account_month_sum
    where cod_ledger = made;
    return made;
end
$$;

revoke all on function finance.import_legacy(text) from public;
grant execute on function finance.import_legacy(text) to dracma_user;
