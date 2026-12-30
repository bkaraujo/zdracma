-- What an administrator changes of the server mode on the screen Administração, over application.yaml. Only the server,
-- logged in as the owner, reads and writes it: no role of a user is granted anything here.
create table app.server_setting (
    txt_name varchar(40) primary key,
    num_value integer not null
);
