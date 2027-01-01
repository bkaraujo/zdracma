//! The types of `screens/facade/local/local_admin_facade`. The functions are in the other files of the directory; a
//! type names the ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const AdminUseCase = @import("application/admin.zig").AdminUseCase;
const local_admin_facade = @import("infrastructure/ui/screens/facade/local/local_admin_facade/local_admin_facade.zig");

/// Who is signed in, and whether a password is theirs.
pub const Verifier = struct {
    context: *anyopaque,
    login_fn: *const fn (*anyopaque) []const u8,
    verify_fn: *const fn (*anyopaque, []const u8, []const u8) anyerror!bool,
};

/// The time: the monotonic clock, and a moment ahead in local time, `HH:MM`.
pub const Clock = struct {
    context: *const anyopaque,
    now_fn: *const fn (*const anyopaque) i64,
    text_fn: *const fn (*const anyopaque, Allocator, i64) Allocator.Error![]const u8,
};

/// The use case behind the port, and the administrator mode. The times are of `clock`, in milliseconds: the mode is on
/// until `until_ms`, and no password is checked before `wait_until_ms`.
pub const LocalAdminFacade = struct {
    use_case: AdminUseCase,
    verifier: Verifier,
    clock: Clock,
    /// Wrong passwords in a row before it waits.
    max_failures: u32 = 5,
    until_ms: i64 = 0,
    failures: u32 = 0,
    wait_until_ms: i64 = 0,

    pub const facade = local_admin_facade.facade;
    pub const now = local_admin_facade.now;
    pub const sudo = local_admin_facade.sudo;
    pub const report = local_admin_facade.report;
};
