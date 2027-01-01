//! Adapter of the port `AccessDirectory` for the server mode: the database does not know who asks. The connection is one
//! of the shared pool, logged in as the owner of the database (whom the policies do not hold), taken by the transaction
//! of the request at its first statement (`Link`); the user is the actor the guard of the route found, and every query
//! names it: a user reads and writes only what is its own, or of a ledger it is in, as its role there allows. The use
//! case checks the actor before; these queries keep to it again. The password of a user of the server is an argon2id
//! hash in `app.app_user`, worked out with no connection held: Entrar reads the hash and gives the connection back
//! before it checks it, Criar usuário hashes before it takes one. The password is never kept, logged or sent to the
//! database. A user the standalone mode made before it kept the hash has only its role of PostgreSQL: the first time, it
//! signs in as that role (`asRole`), and the hash is kept from then on.
//!
//! The interface of `persistence/server_access_directory/`, read as `persistence.server_access_directory`.
const std = @import("std");
/// The cost of the hash: OWASP's for argon2id (19 MiB, two passes).
pub const hash_params = std.crypto.pwhash.argon2.Params.owasp_2id;

const keeping = @import("infrastructure/persistence/server_access_directory/keeping.zig");
pub const hashOf = keeping.hashOf;
pub const keepInitialAdmin = keeping.keepInitialAdmin;
pub const matches = keeping.matches;
pub const reloadPause = keeping.reloadPause;
const server_access_directory = @import("infrastructure/persistence/server_access_directory/server_access_directory.zig");
pub const no_hash = server_access_directory.no_hash;
const types = @import("infrastructure/persistence/server_access_directory/types.zig");
pub const Link = types.Link;
pub const ServerAccessDirectory = types.ServerAccessDirectory;
pub const hash_max = types.hash_max;
pub const sql = types.sql;
