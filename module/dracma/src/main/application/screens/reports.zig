//! What the screens of the desktop ask (Início, Evolução, Patrimônio, Orçamento and the values behind them, Extrato,
//! the drawer of an entry, Parcelamentos, Plano de contas and Projetos), and its answer: in one place, so that the
//! standalone mode computes on its ledger what the server computes for the client, whose screens only draw it. Each
//! report is that of the use case of its screen; the results live in `scratch` and borrow from the ledger: valid until
//! it changes.
//!
//! The interface of `screens/reports/`, for the rest of `screens` and for `screens.zig`, which gives it out.
const screen_reports_use_case = @import("application/screens/reports/screen_reports_use_case.zig");
pub const answer = screen_reports_use_case.answer;
const types = @import("application/screens/reports/types.zig");
pub const Extract = types.Extract;
pub const Planned = types.Planned;
pub const Report = types.Report;
pub const Request = types.Request;
pub const Yearly = types.Yearly;
