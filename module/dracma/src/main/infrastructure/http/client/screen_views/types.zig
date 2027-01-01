//! The types of `client/screen_views`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const reports = @import("application/screens.zig");
const Id = @import("domain/shared.zig").id.Id;
const screen_views = @import("infrastructure/http/client/screen_views/screen_views.zig");

/// Which report: each has one slot.
pub const Tag = std.meta.Tag(reports.Report);

/// What is on the screen, of one ledger at a time. Owns the paths and the bodies of its slots.
pub const ScreenViews = struct {
    gpa: Allocator,
    /// Held while the slots are read or written: the two connections are on different threads.
    guard: std.atomic.Mutex = .unlocked,
    /// The ledger the slots are of.
    ledger: Id = @splat(0),
    slots: std.EnumArray(Tag, ?Slot) = .initFill(null),

    /// The path last asked for, under the ledger, and what the last change says it shows.
    pub const Slot = struct { path: []const u8, body: ?[]const u8 = null };

    /// A report wanted, by its path under the ledger; `again` when it is already on the screen.
    pub const Asked = struct { ledger: Id, path: []const u8, again: bool };

    pub const deinit = screen_views.deinit;
    pub const take = screen_views.take;
    pub const names = screen_views.names;
    pub const give = screen_views.give;
};
