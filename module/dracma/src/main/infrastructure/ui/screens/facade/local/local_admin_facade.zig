//! The facade of the screen Administração in the standalone mode, with no HTTP: the mode is kept here, in memory, for
//! the user of the session; the password typed again is checked by the database (a connection opened with the user's
//! own role, and closed), and wrong ones in a row make it wait as Entrar of the server does.
const std = @import("std");
const Allocator = std.mem.Allocator;

const admin = @import("application/admin.zig").sudo;
const health = @import("application/admin.zig").health;
const facades = @import("application/ports/admin_facade.zig");
const AdminUseCase = @import("application/usecases/admin_use_case.zig").AdminUseCase;
const refusals = @import("domain/shared.zig").refusal;
const Refusal = refusals.Refusal;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.ui.screens.facade.local";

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

    /// Valid while `self` is.
    pub fn facade(self: *LocalAdminFacade) facades.AdminFacade {
        return .{
            .context = self,
            .state_fn = state,
            .enter_fn = enter,
            .leave_fn = leave,
            .report_fn = report,
            .recount_fn = recount,
            .every_ledger = false,
        };
    }

    fn of(context: *anyopaque) *LocalAdminFacade {
        return @ptrCast(@alignCast(context));
    }

    fn now(self: *const LocalAdminFacade) i64 {
        return self.clock.now_fn(self.clock.context);
    }

    fn sudo(self: *LocalAdminFacade, scratch: Allocator) refusals.Outcome(facades.Sudo) {
        const left = @max(self.until_ms - self.now(), 0);
        const lasts = self.use_case.sudo_ms;
        if (left == 0) return .{ .done = .{ .lasts_ms = lasts } };
        const until = self.clock.text_fn(self.clock.context, scratch, left) catch |err| return .{ .refused = unavailable(err) };
        return .{ .done = .{ .remaining_ms = left, .until = until, .lasts_ms = lasts } };
    }

    fn state(context: *anyopaque, scratch: Allocator) refusals.Outcome(facades.Sudo) {
        return of(context).sudo(scratch);
    }

    fn enter(context: *anyopaque, scratch: Allocator, password: []const u8) refusals.Outcome(facades.Sudo) {
        const self = of(context);
        const login = self.verifier.login_fn(self.verifier.context);
        if (!self.use_case.allowed(login)) return .{ .refused = admin.not_admin };
        if (admin.checkPassword(password)) |refusal| return .{ .refused = refusal };
        const at = self.now();
        if (self.wait_until_ms > at) return .{ .refused = admin.wait };
        const right = self.verifier.verify_fn(self.verifier.context, login, password) catch |err| return .{ .refused = unavailable(err) };
        if (!right) {
            self.failures += 1;
            self.wait_until_ms = at + admin.waitAfter(self.failures, self.max_failures);
            self.use_case.answered(false);
            return .{ .refused = admin.refused_password };
        }
        self.failures = 0;
        self.wait_until_ms = 0;
        self.until_ms = self.use_case.until(at);
        self.use_case.answered(true);
        return self.sudo(scratch);
    }

    fn leave(context: *anyopaque) void {
        of(context).until_ms = 0;
    }

    fn report(context: *anyopaque, scratch: Allocator) refusals.Outcome(health.Report) {
        const self = of(context);
        if (!admin.active(self.until_ms, self.now())) return .{ .refused = admin.required };
        return .{ .done = self.use_case.report(scratch) catch |err| return .{ .refused = unavailable(err) } };
    }

    fn recount(context: *anyopaque, scratch: Allocator) refusals.Outcome(@import("application/admin.zig").totals.Recount) {
        const self = of(context);
        if (!admin.active(self.until_ms, self.now())) return .{ .refused = admin.required };
        return .{ .done = self.use_case.recounts.run(scratch) catch |err| {
            _ = unavailable(err);
            return .{ .refused = admin.recount_failed };
        } };
    }
};

fn unavailable(err: anyerror) Refusal {
    const logger = @import("commons/logger.zig");
    logger.warn(module_name, "administration failed: {t}", .{err});
    return Refusal.rule("storage.unavailable");
}
