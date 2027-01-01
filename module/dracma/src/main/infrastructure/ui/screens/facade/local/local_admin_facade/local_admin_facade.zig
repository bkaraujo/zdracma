//! The functions of `screens/facade/local/local_admin_facade`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const facades = @import("application/admin.zig");
const admin = @import("application/admin.zig").sudo;
const health = @import("application/admin.zig").health;
const refusals = @import("domain/shared.zig").refusal;
const Refusal = refusals.Refusal;
const types = @import("infrastructure/ui/screens/facade/local/local_admin_facade/types.zig");
const LocalAdminFacade = types.LocalAdminFacade;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.ui.screens.facade.local.local_admin_facade";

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

pub fn now(self: *const LocalAdminFacade) i64 {
    return self.clock.now_fn(self.clock.context);
}

pub fn sudo(self: *LocalAdminFacade, scratch: Allocator) refusals.Outcome(facades.Sudo) {
    const left = @max(self.until_ms - now(self), 0);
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

pub fn report(context: *anyopaque, scratch: Allocator) refusals.Outcome(health.Report) {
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

fn unavailable(err: anyerror) Refusal {
    const logger = @import("commons/logger.zig");
    logger.warn(module_name, "administration failed: {t}", .{err});
    return Refusal.rule("storage.unavailable");
}
