//! The types of `client/remote_ledger_store`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const std = @import("std");

const Id = @import("domain/shared.zig").id.Id;
const remotes = @import("infrastructure/http/client/remote.zig");
const remote_ledger_store = @import("infrastructure/http/client/remote_ledger_store/remote_ledger_store.zig");

/// What reading or keeping a ledger may fail with; `refusedAs` tells which one each status of the server is.
pub const Error = remotes.Error || error{ Changed, Denied, Expired, Refused, Unclaimed, NoLedger, Invalid };

/// Owns only `versions`: the ledgers it loads are of who asks for them.
pub const RemoteLedgerStore = struct {
    remote: *remotes.Remote,
    /// The version of each ledger as it was last read or kept.
    versions: std.AutoHashMapUnmanaged(Id, u64) = .empty,
    /// The store of the changes, when this one reads over another connection: its versions are the ones kept.
    of: ?*RemoteLedgerStore = null,
    /// Held while `versions` is read or written: the two connections are on different threads.
    guard: std.atomic.Mutex = .unlocked,
    /// What the screens show, which a change asks of the server with it; none, the screens ask after.
    views: ?*@import("infrastructure/http/client/screen_views.zig").ScreenViews = null,

    pub const deinit = remote_ledger_store.deinit;
    pub const store = remote_ledger_store.store;
    pub const load = remote_ledger_store.load;
    pub const hold = remote_ledger_store.hold;
    pub const persist = remote_ledger_store.persist;
};
