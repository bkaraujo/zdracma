//! Driving port of the screen Administração: the administrator mode (how long it still lasts, entering it with the
//! password typed again, leaving it) and the health, ready to show. A refusal comes back as one; a storage or a server
//! that fails, as `storage.unavailable` or the refusal of the client; the report while the mode is off, as
//! `admin.sudo.required`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Recount = @import("application/admin.zig").totals.Recount;
const health = @import("application/admin.zig").health;
const refusals = @import("domain/shared.zig").refusal;
const Refusal = refusals.Refusal;

/// The mode: how long it still lasts (0 is off), when it ends (`HH:MM`, in `scratch`), and how long an entry lasts. In the
/// client mode, the pause between two reloads (F5) too, in seconds.
pub const Sudo = struct { remaining_ms: i64 = 0, until: []const u8 = "", lasts_ms: u64 = 0, reload_pause_s: u32 = 0 };

/// A code of Criar usuário just generated; its texts live in `scratch`.
pub const Code = struct { code: []const u8, login: []const u8, until: []const u8 };

/// The facade as the mode gives it: `context` is the implementation's and goes back to it in each call.
pub const AdminFacade = struct {
    context: *anyopaque,
    state_fn: *const fn (*anyopaque, Allocator) refusals.Outcome(Sudo),
    enter_fn: *const fn (*anyopaque, Allocator, []const u8) refusals.Outcome(Sudo),
    leave_fn: *const fn (*anyopaque) void,
    report_fn: *const fn (*anyopaque, Allocator) refusals.Outcome(health.Report),
    recount_fn: *const fn (*anyopaque, Allocator) refusals.Outcome(Recount),
    /// Whether the recalculation takes every ledger, or only those the user writes in (standalone).
    every_ledger: bool = true,
    /// Only where Criar usuário asks for a code (client mode).
    code_fn: ?*const fn (*anyopaque, Allocator, []const u8) refusals.Outcome(Code) = null,
    /// Keeps the pause typed between two reloads (F5), and answers it in seconds: only where the server keeps one (client
    /// mode).
    reload_pause_fn: ?*const fn (*anyopaque, Allocator, []const u8) refusals.Outcome(u32) = null,

    pub fn state(self: AdminFacade, scratch: Allocator) refusals.Outcome(Sudo) {
        return self.state_fn(self.context, scratch);
    }

    pub fn enter(self: AdminFacade, scratch: Allocator, password: []const u8) refusals.Outcome(Sudo) {
        return self.enter_fn(self.context, scratch, password);
    }

    pub fn leave(self: AdminFacade) void {
        self.leave_fn(self.context);
    }

    /// The report's texts live in `scratch`.
    pub fn report(self: AdminFacade, scratch: Allocator) refusals.Outcome(health.Report) {
        return self.report_fn(self.context, scratch);
    }

    /// Sums the totals by month again; one that fails is refused as `admin.totals.failed`.
    pub fn recount(self: AdminFacade, scratch: Allocator) refusals.Outcome(Recount) {
        return self.recount_fn(self.context, scratch);
    }
};
