-- The one-use codes of Criar usuário in the server mode: one for each CPF, its SHA-256 and until when it is good.
-- Only the server, logged in as the owner, reads them: no role of a user is granted anything here.
create table app.signup_code (
    txt_cpf     varchar(11) primary key check (txt_cpf ~ '^[0-9]{11}$'),
    txt_hash    varchar(64) not null,
    tms_expires timestamptz not null
);
