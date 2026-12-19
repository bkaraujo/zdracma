-- The users of the server mode. There the database does not know who asks: the server logs in once, as the owner, and
-- keeps each user apart itself (the guard of the routes and the use cases). So a user of the server is no role of
-- PostgreSQL: it signs in with the password the server checks, kept here as an argon2id hash in the PHC format. A user
-- of the standalone mode keeps signing in as its role, and has no hash.
alter table app.app_user add column txt_password varchar(200);
