//! The filters of `protocol/http.zig` ready to go in the chain of a server, by the `filter()` of each: `StaticFiles`, the files
//! of a browser client, and `RequestLogger`, the log of each URL asked.
//!
//! The interface of `web/filter/`, whose files are private; the rest of the code reaches it as `filter` of `web.zig`.
const request_logger = @import("web/filter/request_logger/types.zig");
pub const RequestLogger = request_logger.RequestLogger;
const static_files = @import("web/filter/static_files/types.zig");
pub const StaticDirectory = static_files.StaticDirectory;
pub const StaticFile = static_files.StaticFile;
pub const StaticFiles = static_files.StaticFiles;
pub const content_security_policy = static_files.content_security_policy;
