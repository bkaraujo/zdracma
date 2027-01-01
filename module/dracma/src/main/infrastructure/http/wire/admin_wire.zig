//! The messages of the API of the administrator mode (Administração), in Protocol Buffers (`commons/protobuf.zig`): the
//! password typed again, how long the mode still lasts, and the health of the server as the screen shows it, ready
//! (`application/admin.zig`): the client only shows it.
//!
//! The interface of `wire/admin_wire/`, read as `wire.admin`.
const admin_wire = @import("infrastructure/http/wire/admin_wire/admin_wire.zig");
pub const of = admin_wire.of;
pub const reportOf = admin_wire.reportOf;
const types = @import("infrastructure/http/wire/admin_wire/types.zig");
pub const Card = types.Card;
pub const Code = types.Code;
pub const CodeRequest = types.CodeRequest;
pub const Health = types.Health;
pub const Level = types.Level;
pub const Line = types.Line;
pub const Notice = types.Notice;
pub const NoticeLevel = types.NoticeLevel;
pub const Password = types.Password;
pub const Pause = types.Pause;
pub const PauseTyped = types.PauseTyped;
pub const Recount = types.Recount;
pub const Row = types.Row;
pub const Sudo = types.Sudo;
pub const Totals = types.Totals;
