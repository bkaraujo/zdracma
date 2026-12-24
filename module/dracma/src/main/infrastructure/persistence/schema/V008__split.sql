-- The order of the legs of a transaction goes past 999: a purchase may have 999 installments, each one with two legs or
-- more.
alter table finance.transaction_split alter column num_split type integer;
