//! The messages of Importação and Conflitos, in Protocol Buffers (`commons/protobuf.zig`): the file sent and what was
//! chosen of it, the review the server computes, and the transactions held in the queue of conflicts. Ids travel as
//! their 16 bytes, money as cents, a day as days since 1970-01-01. Every default is the zero of its type, as the wire
//! leaves it out.
//!
//! The interface of `wire/import_wire/`, read as `wire.import`.
const import_wire = @import("infrastructure/http/wire/import_wire/import_wire.zig");
pub const choicesFrom = import_wire.choicesFrom;
pub const conflictsOf = import_wire.conflictsOf;
pub const prefixFrom = import_wire.prefixFrom;
pub const prefixesOf = import_wire.prefixesOf;
pub const reviewOf = import_wire.reviewOf;
const types = @import("infrastructure/http/wire/import_wire/types.zig");
pub const Conflicts = types.Conflicts;
pub const DocumentKind = types.DocumentKind;
pub const Held = types.Held;
pub const ImportAccount = types.ImportAccount;
pub const ImportChoice = types.ImportChoice;
pub const ImportFile = types.ImportFile;
pub const ImportLine = types.ImportLine;
pub const ImportPrefix = types.ImportPrefix;
pub const ImportPrefixSpec = types.ImportPrefixSpec;
pub const ImportPrefixes = types.ImportPrefixes;
pub const ImportReview = types.ImportReview;
pub const Issuer = types.Issuer;
pub const LineStatus = types.LineStatus;
pub const Reason = types.Reason;
pub const Source = types.Source;
