//! What every probe of the health measures of the process itself (`application/admin.zig`): the version the build
//! wrote into the binary (`git describe`), when it started and for how long it runs, the memory it holds (the RSS of
//! `/proc/self/statm`) and the recent warnings and errors of the log (`RecentChannel` of `commons/logger.zig`). The times
//! are told in local time, as the log tells them.
//!
//! The interface of `health/process/`, read as `health.process`.
const measures = @import("infrastructure/health/process/measures.zig");
pub const monotonicMs = measures.monotonicMs;
pub const rssOf = measures.rssOf;
pub const startedText = measures.startedText;
const types = @import("infrastructure/health/process/types.zig");
pub const Process = types.Process;
