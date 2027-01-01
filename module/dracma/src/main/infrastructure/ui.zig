//! The native interface: `runWith` opens the window with the facades a mode gives it, and `run`, with the ledger of the
//! device; the `Local*Facade` are those over the use cases of this process.
//!
//! The public API of `ui`: the files of `infrastructure/ui/` are private, and the build refuses them to the rest of the
//! code (`layer`).
const run_of = @import("infrastructure/ui/run.zig");
pub const Facades = run_of.Facades;
pub const Reading = run_of.Reading;
pub const run = run_of.run;
pub const runWith = run_of.runWith;
const screens = @import("infrastructure/ui/screens.zig");
pub const Claim = screens.Claim;
pub const Clock = screens.Clock;
pub const LocalAccessFacade = screens.LocalAccessFacade;
pub const LocalAdminFacade = screens.LocalAdminFacade;
pub const LocalReportFacade = screens.LocalReportFacade;
pub const Verifier = screens.Verifier;
