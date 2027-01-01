//! The changes a client sends to the server: `change` checks each by the rules of the domain and applies it to the ledger
//! read for the request.
//!
//! The public API of `replication` in the application: the files of `application/replication/` are private, and the
//! build refuses them to the rest of the code (`layer`).
const change_of = @import("application/replication/change.zig");
pub const change = change_of.change;
