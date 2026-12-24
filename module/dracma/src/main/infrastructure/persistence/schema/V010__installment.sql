-- Two lines of one installment may be alike in account, memo and item (a payment split by category), which the rules
-- take: the position of each leg (`uq_transaction_split`) is what tells them apart.
alter table finance.transaction_split drop constraint uq_transaction_split_installment;
