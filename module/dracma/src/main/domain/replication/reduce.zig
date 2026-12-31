//! The state of a ledger is the reduction of its events in their total order, repeated ones once.
//!
//! The interface of `replication/reduce/`, read as `replication.reduce`.
const apply_of = @import("domain/replication/reduce/apply.zig");
pub const apply = apply_of.apply;
pub const receive = apply_of.receive;
pub const reduce = apply_of.reduce;
pub const apply_accounts = @import("domain/replication/reduce/apply_accounts.zig");
pub const apply_projects = @import("domain/replication/reduce/apply_projects.zig");
pub const apply_transactions = @import("domain/replication/reduce/apply_transactions.zig");
const types = @import("domain/replication/reduce/types.zig");
pub const Received = types.Received;
