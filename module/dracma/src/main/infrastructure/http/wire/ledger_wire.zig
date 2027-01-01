//! The messages of the API of a ledger between the client and the server, in Protocol Buffers (`commons/protobuf.zig`):
//! one message for each thing of the ledger, and the payloads of the events that change it, with the numbers of the
//! oneof of a payload those of the tags of `domain/replication/event.zig`. The server and the client both import it; neither imports the
//! other. Ids travel as their 16 bytes, money as cents, a date as days since 1970-01-01. What comes from the wire is
//! checked on the way in: a number out of range or a day that is no day is `error.Invalid`.
//!
//! The interface of `wire/ledger_wire/`, read as `wire.ledger`.
const ledger_wire = @import("infrastructure/http/wire/ledger_wire/ledger_wire.zig");
pub const day = ledger_wire.day;
pub const payloadFrom = ledger_wire.payloadFrom;
pub const payloadOf = ledger_wire.payloadOf;
const types = @import("infrastructure/http/wire/ledger_wire/types.zig");
pub const Account = types.Account;
pub const Archiving = types.Archiving;
pub const Budget = types.Budget;
pub const BudgetItem = types.BudgetItem;
pub const Change = types.Change;
pub const Closing = types.Closing;
pub const Created = types.Created;
pub const Deletion = types.Deletion;
pub const Direction = types.Direction;
pub const Error = types.Error;
pub const Group = types.Group;
pub const Inactivation = types.Inactivation;
pub const Item = types.Item;
pub const Kept = types.Kept;
pub const Leg = types.Leg;
pub const LegKind = types.LegKind;
pub const Month = types.Month;
pub const Payload = types.Payload;
pub const Project = types.Project;
pub const Removed = types.Removed;
pub const Rule = types.Rule;
pub const Seen = types.Seen;
pub const State = types.State;
pub const Transaction = types.Transaction;
pub const Type = types.Type;
pub const View = @import("infrastructure/http/wire/view_wire.zig").View;
