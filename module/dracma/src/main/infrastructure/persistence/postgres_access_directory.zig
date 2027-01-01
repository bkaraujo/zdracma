//! Adapter of the port `AccessDirectory` over PostgreSQL: the session of the user is a connection that logs in with its
//! own role, so the policies of the database see who it is and show it only its ledgers. Creating a user is the one
//! thing done as the owner of the database, on a connection opened for it and closed after. The password is only passed
//! to the server (or to the SCRAM verifier); it is never kept or logged.
//!
//! The interface of `persistence/postgres_access_directory/`, for the rest of `persistence/` and for `persistence.zig`,
//! which gives it out.
const types = @import("infrastructure/persistence/postgres_access_directory/types.zig");
pub const PostgresAccessDirectory = types.PostgresAccessDirectory;
