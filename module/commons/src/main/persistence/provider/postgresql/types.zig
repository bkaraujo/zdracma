//! The types of `persistence/provider/postgresql`. The functions are in the other files of the directory; a type names the
//! ones that are its methods, so that `PgConnection.open(...)` reaches `driver.zig`.
const std = @import("std");
const Allocator = std.mem.Allocator;
const net = std.Io.net;

const concurrency = @import("concurrency.zig");
const driver = @import("persistence/driver/types.zig");
const authentication = @import("persistence/provider/postgresql/authentication.zig");
const drivers = @import("persistence/provider/postgresql/driver.zig");
const executors = @import("persistence/provider/postgresql/executor.zig");
const natives = @import("persistence/provider/postgresql/native.zig");
const portables = @import("persistence/provider/postgresql/portable.zig");
const row_functions = @import("persistence/provider/postgresql/rows.zig");

/// Where to connect and as whom; the texts are only read while the connection opens. `schema` is the `search_path`.
pub const Options = struct {
    host: []const u8 = "localhost",
    port: u16 = 5432,
    database: []const u8,
    user: []const u8,
    password: []const u8,
    schema: []const u8 = "public",
    timeouts: driver.Timeouts = .{},
};

/// `AuthenticationFailed`: the server did not take the user and the password (SQLSTATE `28P01` or `28000`), or did not
/// prove it knows the password. `UnsupportedAuthentication`: one this client has not, or the password asked in clear by a
/// server that is not on this machine. `TooManyConnections`: the server, the database or the user has no room for one more
/// (SQLSTATE `53300`).
pub const Error = error{ Postgres, ConnectionLost, Protocol, UnsupportedAuthentication, AuthenticationFailed, TooManyConnections };

/// A message of the server; `body` is a slice of the read buffer, valid until the next one is read.
pub const Message = struct { tag: u8, body: []const u8 };

/// How a connection reaches the server: a non-blocking `Socket` where fibers run, a `std.Io` stream elsewhere.
pub const Transport = if (concurrency.fibers_supported) Native else Portable;

/// Over a `Socket`, which gives up after the patience set.
pub const Native = struct {
    socket: concurrency.Socket,
    reader: concurrency.Socket.Reader = undefined,
    writer: concurrency.Socket.Writer = undefined,

    pub const open = natives.open;
    pub const patience = natives.patience;
    pub const attach = natives.attach;
    pub const close = natives.close;
};

/// Over a stream of `std.Io`, which waits with no limit.
pub const Portable = struct {
    stream: net.Stream,
    reader: net.Stream.Reader = undefined,
    writer: net.Stream.Writer = undefined,

    pub const open = portables.open;
    pub const patience = portables.patience;
    pub const attach = portables.attach;
    pub const close = portables.close;
};

/// How far SCRAM went. Once it begins the server has to prove it knows the password too: one that skips a step, or asks
/// for the password in clear, is refused.
pub const Proof = enum {
    none,
    first,
    final,
    proven,

    pub const after = authentication.after;
};

/// The adapter of the port `Connection`, on the heap from `open` to `close`: the transport reads and writes in its
/// buffers. Who uses it has only the port, `connection`.
pub const PgConnection = struct {
    connection: driver.Connection,
    gpa: Allocator,
    io: std.Io,
    transport: Transport,
    read_buffer: [16 * 1024]u8 = undefined,
    write_buffer: [4 * 1024]u8 = undefined,

    pub const vtable: driver.Connection.VTable = .{
        .query = drivers.query,
        .next = row_functions.next,
        .cell = row_functions.cell,
        .script = drivers.script,
        .setTimeouts = drivers.setTimeouts,
        .ping = drivers.ping,
        .close = drivers.close,
    };

    pub const open = drivers.open;
    pub const of = drivers.of;
};

/// The pool of connections to PostgreSQL; what it lends is the port.
pub const Pool = concurrency.ObjectPool(driver.Connection);

/// What the factory of a `Pool` needs to open its connections; it must outlive the pool.
pub const PoolSource = struct {
    gpa: Allocator,
    io: std.Io,
    options: Options,
    /// The last connection asked for could not be opened: said in the log once, not at each try.
    failing: std.atomic.Value(bool) = .init(false),
    /// The last one asked for was refused because the server takes no more: the pool then waits for one of its own.
    crowded: std.atomic.Value(bool) = .init(false),
};

/// The port `Executor` over a connection; `rows` are those of the last `query`, which its cursor walks, so it must not
/// move meanwhile. It does not own the connection.
pub const PgExecutor = struct {
    connection: *driver.Connection,
    rows: driver.Rows = undefined,

    pub const executor = executors.executor;
};
