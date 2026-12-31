//! The facade of the screen Administração in the client mode: each call goes to the routes of the administrator mode
//! of the server (`infrastructure/http/server/admin_routes.zig`), where the mode is kept in the session and the health
//! is measured. The screen shows what the server refused; a server that cannot be reached is refused as
//! `server.unreachable`, anything else that fails as `server.failed`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const health = @import("application/admin.zig").health;
const facades = @import("application/ports/admin_facade.zig");
const refusals = @import("domain/shared.zig").refusal;
const Refusal = refusals.Refusal;
const remotes = @import("infrastructure/http/client/remote.zig");
const wire = @import("infrastructure/http/wire/admin_wire.zig");

/// The route that tells whether the mode is on, enters it and leaves it.
const sudo_path = "/api/v1/admin/sudo";

/// Keeps nothing of its own: the mode is in the session, on the server. `remote` is not owned.
pub const RemoteAdminFacade = struct {
    remote: *remotes.Remote,

    /// Valid while `self` is.
    pub fn facade(self: *RemoteAdminFacade) facades.AdminFacade {
        return .{
            .context = self,
            .state_fn = state,
            .enter_fn = enter,
            .leave_fn = leave,
            .report_fn = report,
            .code_fn = signupCode,
            .reload_pause_fn = reloadPause,
            .recount_fn = recount,
        };
    }

    fn of(context: *anyopaque) *RemoteAdminFacade {
        return @ptrCast(@alignCast(context));
    }

    fn state(context: *anyopaque, scratch: Allocator) refusals.Outcome(facades.Sudo) {
        return sudoOf(of(context).remote.call(wire.Sudo, scratch, .get, sudo_path, null));
    }

    fn enter(context: *anyopaque, scratch: Allocator, password: []const u8) refusals.Outcome(facades.Sudo) {
        return sudoOf(of(context).remote.call(wire.Sudo, scratch, .post, sudo_path, wire.Password{ .password = password }));
    }

    /// The mode ends here whatever the server says: a server that cannot be reached ends it by itself in time, and one
    /// where the session was closed has already ended it.
    fn leave(context: *anyopaque) void {
        if (of(context).remote.token.items.len == 0) return;
        var arena = std.heap.ArenaAllocator.init(of(context).remote.gpa);
        defer arena.deinit();
        _ = of(context).remote.call(void, arena.allocator(), .delete, sudo_path, null) catch {};
    }

    fn signupCode(context: *anyopaque, scratch: Allocator, login: []const u8) refusals.Outcome(facades.Code) {
        const asked: wire.CodeRequest = .{ .login = login };
        const outcome = of(context).remote.call(wire.Code, scratch, .post, "/api/v1/admin/signup-codes", asked) catch |err|
            return .{ .refused = refusalOf(err) };
        return switch (outcome) {
            .done => |sent| .{ .done = .{ .code = sent.code, .login = sent.login, .until = sent.until } },
            .refused => |refused| .{ .refused = refused.refusal },
        };
    }

    fn report(context: *anyopaque, scratch: Allocator) refusals.Outcome(health.Report) {
        const outcome = of(context).remote.call(wire.Health, scratch, .get, "/api/v1/admin/health", null) catch |err|
            return .{ .refused = refusalOf(err) };
        return switch (outcome) {
            .done => |sent| .{ .done = wire.reportOf(scratch, sent) catch |err| return .{ .refused = refusalOf(err) } },
            .refused => |refused| .{ .refused = refused.refusal },
        };
    }

    fn reloadPause(context: *anyopaque, scratch: Allocator, seconds: []const u8) refusals.Outcome(u32) {
        const typed: wire.PauseTyped = .{ .seconds = seconds };
        const outcome = of(context).remote.call(wire.Pause, scratch, .put, "/api/v1/admin/reload-pause", typed) catch |err|
            return .{ .refused = refusalOf(err) };
        return switch (outcome) {
            .done => |kept| .{ .done = kept.seconds },
            .refused => |refused| .{ .refused = refused.refusal },
        };
    }

    fn recount(context: *anyopaque, scratch: Allocator) refusals.Outcome(@import("application/admin.zig").totals.Recount) {
        const outcome = of(context).remote.call(wire.Recount, scratch, .post, "/api/v1/admin/totals", null) catch |err| return .{
            .refused = if (err == error.Failed) @import("application/admin.zig").sudo.recount_failed else refusalOf(err),
        };
        return switch (outcome) {
            .done => |sent| .{ .done = .{ .ledgers = sent.ledgers, .fixed = sent.fixed } },
            .refused => |refused| .{ .refused = refused.refusal },
        };
    }
};

fn sudoOf(answered: (remotes.Error || Allocator.Error)!remotes.Outcome(wire.Sudo)) refusals.Outcome(facades.Sudo) {
    const outcome = answered catch |err| return .{ .refused = refusalOf(err) };
    return switch (outcome) {
        .done => |sudo| .{ .done = .{
            .remaining_ms = @intCast(@min(sudo.remaining_ms, std.math.maxInt(i64))),
            .until = sudo.until,
            .lasts_ms = sudo.lasts_ms,
            .reload_pause_s = sudo.reload_pause_s,
        } },
        .refused => |refused| .{ .refused = refused.refusal },
    };
}

fn refusalOf(err: (remotes.Error || Allocator.Error)) Refusal {
    return switch (err) {
        error.Unreachable => remotes.unreachable_refusal,
        else => remotes.failed_refusal,
    };
}
