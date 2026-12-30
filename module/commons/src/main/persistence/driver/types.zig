//! The types of `persistence/driver`, what every provider shares: the port `Connection`, with its `Rows`, and what the log
//! shows of a statement. The functions are in the other files of the directory; a type names the ones that are its methods.
const connections = @import("persistence/driver/connection.zig");
const row_functions = @import("persistence/driver/rows.zig");
const statement_log = @import("persistence/driver/statement_log.zig");
const time = @import("time.zig");

/// A text parameter; null is SQL `NULL`.
pub const Param = ?[]const u8;

/// How long to wait for the server, in milliseconds; 0 is no limit.
pub const Timeouts = struct {
    /// To connect, for each answer until the session is open, and for a `ping`.
    connect_ms: u32 = 5_000,
    /// The server cancels a statement past it, and the connection goes on.
    statement_ms: u32 = 30_000,
    /// For the server to say something while it owes an answer; past it, the connection is lost. Above `statement_ms`, so
    /// that a server that is alive answers first.
    response_ms: u32 = 40_000,
    /// The server closes a session that keeps a transaction open and asks nothing for this long, so what died in the
    /// middle of it lets go of its locks.
    idle_transaction_ms: u32 = 60_000,

    pub const unlimited = connections.unlimited;
};

/// Where the session is as to transactions; in a `failed` one the server takes nothing but its end.
pub const Transaction = enum { none, open, failed };

/// The port of a session with a database: what is the same in any of them, and the functions of the adapter that a
/// provider gives (`PgConnection` of `postgresql`), which has it as a field and finds itself from it. So it is used by
/// pointer, never copied. The adapter opens it; `close` frees it.
///
/// One `Connection` per thread or fiber at a time. A `Row` lives until the next call.
pub const Connection = struct {
    vtable: *const VTable,
    timeouts: Timeouts,
    /// The connection cannot be used anymore: open another one.
    broken: bool = false,
    /// The server checked the password to open it. One that trusts who connects opens with any password, which then proves
    /// nothing about who gave it.
    password_checked: bool = false,
    transaction: Transaction = .none,
    /// The last error the server sent, and its SQLSTATE (`28P01`, `23505`...; empty when it sent none).
    message_buffer: [256]u8 = undefined,
    message_len: usize = 0,
    code_buffer: [5]u8 = undefined,
    code_len: usize = 0,

    /// What an adapter does.
    pub const VTable = struct {
        /// Sends a statement; its rows are then asked for with `next`.
        query: *const fn (self: *Connection, sql: []const u8, params: []const Param) anyerror!void,
        /// The next row of the statement under way, as the adapter keeps it; null when there are no more.
        next: *const fn (self: *Connection) anyerror!?[]const u8,
        /// The text of a column of a row of `next`; null is SQL `NULL`.
        cell: *const fn (row: []const u8, column: usize) ?[]const u8,
        script: *const fn (self: *Connection, sql: []const u8) anyerror!void,
        setTimeouts: *const fn (self: *Connection, timeouts: Timeouts) anyerror!void,
        ping: *const fn (self: *Connection) anyerror!void,
        close: *const fn (self: *Connection) void,
    };

    pub const query = connections.query;
    pub const exec = connections.exec;
    pub const script = connections.script;
    pub const setTimeouts = connections.setTimeouts;
    pub const ping = connections.ping;
    pub const close = connections.close;
    pub const lastMessage = connections.lastMessage;
    pub const lastCode = connections.lastCode;
};

/// The rows of a query, read from the server as `next` asks for them.
pub const Rows = struct {
    connection: *Connection,
    done: bool = false,
    /// When the query was sent, for the timing log.
    started: time.clock.Stopwatch,

    pub const next = row_functions.next;
    pub const end = row_functions.end;
    pub const finish = row_functions.finish;
};

/// A row of the adapter: it, and the values taken from it, live until the next call on the connection.
pub const Row = struct {
    vtable: *const Connection.VTable,
    data: []const u8,

    pub const get = row_functions.get;
    pub const text = row_functions.text;
};

/// The SQL in one line of the log; one that quotes a password stops at its first quote.
pub const LoggedSql = struct {
    text: []const u8,

    pub const format = statement_log.formatSql;
};

/// `$1='a', $2=null`; all hidden in a statement that handles a password or a hash of one.
pub const LoggedParams = struct {
    sql: []const u8,
    values: []const Param,

    pub const format = statement_log.formatParams;
};
