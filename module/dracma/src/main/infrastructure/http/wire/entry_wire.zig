//! The messages of the drawer of an entry, in Protocol Buffers (`commons/protobuf.zig`): what it shows comes ready from
//! the server, and Salvar, Estornar and taking a reversal back go as these. Ids travel as their 16 bytes, money as cents,
//! a day as days since 1970-01-01. `version` is that of the ledger the drawer read: a change over another is a conflict.
//!
//! The interface of `wire/entry_wire/`, read as `wire.entry`.
const entry_wire = @import("infrastructure/http/wire/entry_wire/entry_wire.zig");
pub const editFrom = entry_wire.editFrom;
pub const entryOf = entry_wire.entryOf;
pub const sheetFrom = entry_wire.sheetFrom;
const types = @import("infrastructure/http/wire/entry_wire/types.zig");
pub const EditLine = types.EditLine;
pub const Entry = types.Entry;
pub const EntryChoice = types.EntryChoice;
pub const EntryEdit = types.EntryEdit;
pub const EntryLine = types.EntryLine;
pub const EntryReversal = types.EntryReversal;
pub const EntryYear = types.EntryYear;
