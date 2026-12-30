//! The types of `web/filter/request_logger`. The functions are in `request_logger.zig`; a type names the ones that are its
//! methods.
const http = @import("protocol/http.zig");
const request_loggers = @import("web/filter/request_logger/request_logger.zig");

/// Says in the log, at `debug`, each URL asked of the server and how long its answer took. It keeps nothing.
pub const RequestLogger = struct {
    pub const filter = request_loggers.filter;
};

/// The method of a request, in upper case, its path and its query, for `{f}`.
pub const LoggedUrl = struct {
    request: *const http.Request,

    pub const format = request_loggers.format;
};
