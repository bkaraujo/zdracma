//! Use cases of Início and Evolução as the server computes them, so that a client only draws them. Início: the money that
//! came into and went out of the accounts of money (bank and cash) month by month up to today's. Evolução: Receitas,
//! each account right under Despesas and the result, month by month in a year, with the total and the average (of the
//! months gone by since the first with any movement), each expense month as a share of the month's income and tinted
//! against its average; and what a value is made of (its transactions). The results live in `scratch` and borrow from
//! the ledger: valid until it changes.
//!
//! The interface of `reporting/overview/`, read as `reporting.overview`.
const overview_use_case = @import("application/reporting/overview/overview_use_case.zig");
pub const described = overview_use_case.described;
pub const homePart = overview_use_case.homePart;
pub const yearPart = overview_use_case.yearPart;
const types = @import("application/reporting/overview/types.zig");
pub const Asked = types.Asked;
pub const Cell = types.Cell;
pub const Detail = types.Detail;
pub const Entry = types.Entry;
pub const Evolution = types.Evolution;
pub const Heat = types.Heat;
pub const Home = types.Home;
pub const Kind = types.Kind;
pub const Moved = types.Moved;
pub const OverviewUseCase = types.OverviewUseCase;
pub const Row = types.Row;
pub const Spec = types.Spec;
