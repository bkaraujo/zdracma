//! What a screen of the desktop asks (`Request`) and its answer (`Report`): `answer` computes it on a ledger in memory,
//! `ScreenReadingUseCase` on the part of it the screen reads, and `ReportFacade` is the port the screens ask through.
//!
//! The public API of `screens` in the application: the files of `application/screens/` are private, and the build
//! refuses them to the rest of the code (`layer`).
const facade = @import("application/screens/facade.zig");
pub const Answer = facade.Answer;
pub const Asked = facade.Asked;
pub const ReportFacade = facade.ReportFacade;
const reading = @import("application/screens/reading.zig");
pub const ScreenReadingUseCase = reading.ScreenReadingUseCase;
pub const partOf = reading.partOf;
const reports = @import("application/screens/reports.zig");
pub const Extract = reports.Extract;
pub const Planned = reports.Planned;
pub const Report = reports.Report;
pub const Request = reports.Request;
pub const Yearly = reports.Yearly;
pub const answer = reports.answer;
