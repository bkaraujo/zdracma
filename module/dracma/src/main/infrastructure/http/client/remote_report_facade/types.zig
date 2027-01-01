//! The types of `client/remote_report_facade`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const facades = @import("application/screens.zig");
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const remotes = @import("infrastructure/http/client/remote.zig");
const remote_report_facade = @import("infrastructure/http/client/remote_report_facade/remote_report_facade.zig");

/// A request: what comes under its ledger is made by `of`.
pub const Path = struct {
    arena: Allocator,
    ledger: Id,
    again: bool,
};

/// Owns nothing: the reports are made in the arena of who asks.
pub const RemoteReportFacade = struct {
    remote: *remotes.Remote,
    /// What the screens show, and what the last change says of it; none, each report is asked for.
    views: ?*@import("infrastructure/http/client/screen_views.zig").ScreenViews = null,

    pub const facade = remote_report_facade.facade;
    pub const asked = remote_report_facade.asked;
};

/// Which report: what `Read` finds its message by.
pub const Tag = std.meta.Tag(facades.Report);
