//! The reports as the screens show them: `overview`, Início and Evolução; `worth`, Patrimônio; `ReportingUseCase`, the
//! reports of the domain as they are.
//!
//! The public API of `reporting` in the application: the files of `application/reporting/` are private, and the build
//! refuses them to the rest of the code (`layer`).
pub const overview = @import("application/reporting/overview.zig");
const use_case = @import("application/reporting/use_case.zig");
pub const ReportingUseCase = use_case.ReportingUseCase;
pub const worth = @import("application/reporting/worth.zig");
