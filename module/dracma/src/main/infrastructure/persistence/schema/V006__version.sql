-- The version of a ledger, for the server mode: a change made on what a client read is kept only while the ledger is
-- still at the version the client read, and moves it one up (an optimistic lock: no row is held while the client
-- works); a change on an older version is refused, and the client reads the ledger again.
alter table finance.ledger add column num_version bigint not null default 0;
