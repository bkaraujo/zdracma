-- The standalone mode moves the version of the ledger up too (V006): a client of the server that read it before has to read
-- it again.
grant update (num_version) on finance.ledger to dracma_user;

-- Removing a ledger holds its row first, as every change of it does: taking the legs first ended in a deadlock with a
-- change on its way.
create or replace function finance.remove_ledger(p_ledger uuid) returns void
    language plpgsql volatile security definer
    set search_path = pg_catalog, pg_temp
as $$
begin
    if p_ledger not in (select finance.owned_ledgers()) then
        raise exception 'only an owner removes a ledger' using errcode = '42501';
    end if;
    perform from finance.ledger where id_ledger = p_ledger for update;
    delete from finance.transaction_split where cod_ledger = p_ledger;
    delete from finance.ledger where id_ledger = p_ledger;
end
$$;
