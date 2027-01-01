//! The types of `persistence/postgres_access_directory`. The functions are in the other files of the directory; a type
//! names the ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const access = @import("application/access.zig");
const persistence = @import("commons/persistence.zig");
const pg = persistence.postgresql;
const postgres_access_directory = @import("infrastructure/persistence/postgres_access_directory/postgres_access_directory.zig");
const Holder = @import("infrastructure/persistence/schema/startup.zig").Holder;

/// The adapter: it owns the connection of the session, closed by `deinit`, and borrows the holder and the twin.
pub const PostgresAccessDirectory = struct {
    gpa: Allocator,
    io: std.Io,
    /// Host, port and database; the user and the password are of the owner, who creates users.
    options: pg.Options,
    /// The claim of the mode on the database: without it nothing is written (`error.Unclaimed`). None, it is not asked.
    holder: ?*Holder = null,
    /// The connection of the user of the session; null before signing in.
    session: ?*persistence.Connection = null,
    /// The directory that only reads: its session is opened and closed with this one, so that the lists and the opening
    /// of a ledger never wait for a change. It signs in and writes nothing itself.
    twin: ?*PostgresAccessDirectory = null,
    /// Held by whoever uses the session of this directory when it is a twin: it is closed from another thread.
    guard: std.Io.Mutex = .init,
    /// The login and the name of the user of the session.
    login: [access.login_max]u8 = undefined,
    login_len: usize = 0,
    name: [4 * access.name_max]u8 = undefined,
    name_len: usize = 0,

    pub const directory = postgres_access_directory.directory;
    pub const deinit = postgres_access_directory.deinit;
    pub const connection = postgres_access_directory.connection;
    pub const claimed = postgres_access_directory.claimed;
    pub const pair = postgres_access_directory.pair;
    pub const verify = postgres_access_directory.verify;
    pub const signedLogin = postgres_access_directory.signedLogin;
    pub const createUser = postgres_access_directory.createUser;
};
