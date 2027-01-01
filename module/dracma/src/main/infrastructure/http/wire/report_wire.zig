//! The messages of the reports the server computes (Início, Evolução and Patrimônio), in Protocol Buffers
//! (`commons/protobuf.zig`): what a report shows comes ready from the server, and the client only draws it. Ids travel
//! as their 16 bytes, money as cents, a day as days since 1970-01-01, a share in hundredths of a percent. Every default
//! is the zero of its type, as the wire leaves it out.
//!
//! The interface of `wire/report_wire/`, read as `wire.report`.
const report_wire = @import("infrastructure/http/wire/report_wire/report_wire.zig");
pub const detailFrom = report_wire.detailFrom;
pub const detailOf = report_wire.detailOf;
pub const evolutionFrom = report_wire.evolutionFrom;
pub const evolutionOf = report_wire.evolutionOf;
pub const homeFrom = report_wire.homeFrom;
pub const homeOf = report_wire.homeOf;
pub const memoryFrom = report_wire.memoryFrom;
pub const memoryOf = report_wire.memoryOf;
pub const netWorthFrom = report_wire.netWorthFrom;
pub const netWorthOf = report_wire.netWorthOf;
const types = @import("infrastructure/http/wire/report_wire/types.zig");
pub const Entry = types.Entry;
pub const Error = types.Error;
pub const Evolution = types.Evolution;
pub const EvolutionCell = types.EvolutionCell;
pub const EvolutionDetail = types.EvolutionDetail;
pub const EvolutionKind = types.EvolutionKind;
pub const EvolutionRow = types.EvolutionRow;
pub const Heat = types.Heat;
pub const Home = types.Home;
pub const HomeMonth = types.HomeMonth;
pub const Memory = types.Memory;
pub const MemoryLine = types.MemoryLine;
pub const NetWorth = types.NetWorth;
pub const WorthKind = types.WorthKind;
pub const WorthPart = types.WorthPart;
pub const WorthRow = types.WorthRow;
