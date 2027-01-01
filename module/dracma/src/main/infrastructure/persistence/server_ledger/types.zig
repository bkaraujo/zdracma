//! The types of `persistence/server_ledger`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const shared = @import("application/ledger.zig");
const ids = @import("domain/shared.zig").id;
const Link = @import("infrastructure/persistence/server_access_directory.zig").Link;
const server_ledger = @import("infrastructure/persistence/server_ledger/server_ledger.zig");

/// The adapter for one request: its connection comes from `link`, which outlives it.
pub const ServerLedger = struct {
    link: Link,
    /// The user of the session; none, nothing is read nor kept.
    me: ?ids.Id = null,

    /// The ledger whole, or what a screen shows of it.
    pub const What = union(enum) { whole, part: shared.Part };

    pub const port = server_ledger.port;
    pub const read = server_ledger.read;
    pub const write = server_ledger.write;
};
