//! The reports of the screens in the standalone mode, with no HTTP: each one reads its part of the ledger and is computed
//! by the use case, as the server does for the client mode. A session whose connection fell is `expired`; anything else
//! that fails is logged and refused as `storage.unavailable`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const facades = @import("application/ports/report_facade.zig");
const ScreenReadingUseCase = @import("application/usecases/screen_reading_use_case.zig").ScreenReadingUseCase;
const Id = @import("domain/shared.zig").id.Id;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.ui.screens.facade.local";

/// The use case behind the port; it must outlive the facade it gives, which points to it.
pub const LocalReportFacade = struct {
    use_case: ScreenReadingUseCase,

    /// Valid while `self` is.
    pub fn facade(self: *LocalReportFacade) facades.ReportFacade {
        return .{ .context = self, .read_fn = read, .kept_here = true };
    }

    fn read(context: *anyopaque, scratch: Allocator, ledger: Id, asked: facades.Asked) facades.Answer {
        const self: *LocalReportFacade = @ptrCast(@alignCast(context));
        const report = self.use_case.read(scratch, ledger, asked.request) catch |err| {
            if (err == error.Expired) return .expired;
            const logger = @import("commons/logger.zig");
            logger.warn(module_name, "report not read: {t}", .{err});
            return .{ .refused = .rule("storage.unavailable") };
        };
        return .{ .report = report };
    }
};
