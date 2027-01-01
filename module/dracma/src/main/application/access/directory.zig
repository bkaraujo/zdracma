//! Driven port: where the users, the ledgers, their members and the invitations are kept, and who the user of the
//! session is. The adapter (a database, memory) is given by whoever builds the application; the database decides who
//! may do what. What it refuses comes back as one of `Refused`; any other error is of the storage.
//!
//! The interface of `access/directory/`, read as `access.directory`.
const types = @import("application/access/directory/types.zig");
pub const AccessDirectory = types.AccessDirectory;
pub const Code = types.Code;
pub const Credentials = types.Credentials;
pub const Invite = types.Invite;
pub const NewUser = types.NewUser;
pub const Refused = types.Refused;
