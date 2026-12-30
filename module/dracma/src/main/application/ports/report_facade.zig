//! Driving port of the screens of the reports in the client mode: the report computed where the ledger is kept, by the
//! use case of the screen (`usecases/screen_reports_use_case.zig`), so that the client only draws it. The other modes
//! have no facade: they compute on their own ledger.
const std = @import("std");
const Allocator = std.mem.Allocator;

const reports = @import("application/usecases/screen_reports_use_case.zig");
const Id = @import("domain/shared/id.zig").Id;
const Refusal = @import("domain/shared/refusal.zig").Refusal;

/// The report, why there is none, or that the session ended on the server.
pub const Answer = union(enum) { report: reports.Report, refused: Refusal, expired };

/// The facade as the client mode gives it: `context` is the implementation's and goes back to it in each call.
pub const ReportFacade = struct {
    context: *anyopaque,
    read_fn: *const fn (*anyopaque, Allocator, Id, Asked) Answer,
    /// A change kept is worked out here for the report on the screen, on the ledger it was made on, still in memory
    /// (standalone): nothing is read after it. In the client mode the answer of the server to the change brings that.
    kept_here: bool = false,

    /// The report asked of `ledger`; its texts live in `scratch`.
    pub fn read(self: ReportFacade, scratch: Allocator, ledger: Id, asked: Asked) Answer {
        return self.read_fn(self.context, scratch, ledger, asked);
    }
};

/// `again`: the screen already shows this report, and the ledger changed under it.
pub const Asked = struct { request: reports.Request, again: bool = false };
