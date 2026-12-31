-- A rule of the import gives the line whose name starts with its prefix a description, a category and a note, each one
-- optional, at least one there. Without its account a rule is still of its ledger: it goes with it, by a key of its own.
-- Deleting an account still takes the rules that point to it: the ones with a description or a note let go of it first
-- (`release_rules`, `finance_rows.zig`).
alter table finance.category_rule
    alter column cod_account drop not null,
    add column txt_description varchar(80),
    add column txt_note varchar(500),
    add constraint ck_category_rule_gives check (num_nonnulls(cod_account, txt_description, txt_note) > 0),
    add constraint fk_rule_ledger foreign key (cod_ledger) references finance.ledger (id_ledger) on delete cascade;
