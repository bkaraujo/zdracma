// file_length: 506
//! The methods of `Administration`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const facades = @import("application/admin.zig");
const Refusal = @import("domain/shared.zig").refusal.Refusal;
const gates = @import("infrastructure/ui/screens/access/gate.zig");
const Here = gates.Here;
const types = @import("infrastructure/ui/screens/admin/admin/types.zig");
const Administration = types.Administration;
const refresh_ms = types.refresh_ms;
const requests = @import("infrastructure/ui/screens/admin/requests.zig");

pub fn init(gpa: Allocator, facade: facades.AdminFacade) Administration {
    return .{
        .facade = facade,
        .asking = .init(gpa),
        .leaving = .init(gpa),
        .coding = .init(gpa),
        .password = .init(gpa),
        .arena = .init(gpa),
        .level = .init(gpa),
        .signup = .init(gpa),
        .pause = .init(gpa),
        .maintenance = .init(gpa),
    };
}

pub fn deinit(self: *Administration) void {
    self.asking.deinit();
    self.leaving.deinit();
    self.coding.deinit();
    self.level.deinit();
    self.signup.deinit();
    self.pause.deinit();
    self.maintenance.deinit();
    self.arena.deinit();
    self.password.deinit();
}

/// The session ended, and the mode with it, where it is kept too: the next session asks the password again.
pub fn reset(self: *Administration) !void {
    self.expired = false;
    self.asked = false;
    if (self.phase == .unknown) return;
    try leave(self);
    self.phase = .unknown;
    self.until_ms = 0;
    self.password.clear();
    self.signup.clear();
    self.said = .{};
    self.failed = .{};
    forget(self);
    self.chosen = 0;
    self.offset = 0;
    self.maintenance.clear();
}

/// When the screen wants its next frame: the next reading, or the end of the mode.
pub fn wake(self: *const Administration, now: i64) ?i64 {
    if (self.phase != .on) return null;
    return @max(@min(self.read_ms + refresh_ms, self.until_ms), now);
}

pub fn forget(self: *Administration) void {
    if (self.phase != .on) {
        self.signup.clear();
        self.maintenance.confirming = false;
    }
    self.report = null;
    _ = self.arena.reset(.retain_capacity);
}

/// The mode ended: what was shown in it goes.
pub fn over(self: *Administration) void {
    self.phase = .expired;
    forget(self);
}

/// The mode as the facade tells it.
pub fn kept(self: *Administration, sudo: facades.Sudo, now: i64) !void {
    self.lasts_ms = sudo.lasts_ms;
    try self.pause.show(sudo.reload_pause_s);
    if (sudo.remaining_ms <= 0) return;
    self.phase = .on;
    self.until_ms = now + sudo.remaining_ms;
    self.until.set(sudo.until);
    self.read_ms = now - refresh_ms;
}

/// Leaves the mode where it is kept; what was being asked no longer matters.
pub fn leave(self: *Administration) !void {
    self.asking.drop();
    self.coding.drop();
    self.pause.asking.drop();
    self.leaving.drop();
    try self.leaving.ask(self.lanes.write, self.facade, .{ .request = .leave });
}

/// Asks the facade, and acts on the answer: at once, or when it lands. Nothing while another is on its way.
pub fn ask(self: *Administration, here: Here, request: requests.Request) !void {
    if (self.asking.waiting) return;
    const side = self.lanes.of(request, self.facade);
    try self.asking.ask(side.runner, side.facade, .{ .request = request });
    try self.settle(here);
}

/// Acts on the answer that landed, if one did.
// unwraps: 1
pub fn settle(self: *Administration, here: Here) !void {
    const answer = self.asking.take() orelse return;

    const copies = @import("infrastructure/ui/shell.zig").copy;
    switch (answer.args.request) {
        .state => switch (answer.result.sudo) {
            .done => |sudo| try self.kept(sudo, here.now),
            .refused => |why| if (!self.ended(why)) self.said.set(try here.said(why)),
        },
        .enter => switch (answer.result.sudo) {
            .refused => |why| if (!self.ended(why)) self.said.set(try here.said(why)),
            .done => |sudo| {
                self.said = .{};
                self.phase = .locked;
                try self.kept(sudo, here.now);
                if (self.phase == .on) try here.told("admin.ui.mode.entered", &.{.{ .name = "until", .value = .{ .text = self.until.text() } }});
            },
        },
        // The health; out of the mode, the screen says it ended.
        .report => |sent| {
            forget(self);
            switch (answer.result.report) {
                .done => |found| {
                    self.report = try copies.deep(self.arena.allocator(), found);
                    self.failed = .{};
                    if (sent.asked) try here.told("admin.ui.health.updated", &.{});
                },
                .refused => |why| try refused(self, here, why),
            }
        },
        // Asked by `leaving`, whose answer is not taken; the code, by `coding`; the pause, by its card; the totals, by
        // `maintenance`.
        .leave, .code, .pause, .recount => unreachable,
    }
}

/// Whether `why` is the end of the session.
pub fn ended(self: *Administration, why: Refusal) bool {
    if (!std.mem.eql(u8, why.key, gates.expired_key)) return false;
    self.expired = true;
    return true;
}

fn refused(self: *Administration, here: Here, why: Refusal) !void {
    if (std.mem.eql(u8, why.key, "admin.sudo.required")) return self.over();
    if (self.ended(why)) return;
    // A notice over the window, once until the refusal changes: the health reads again every few seconds.
    const text = try here.said(why);
    if (!std.mem.eql(u8, text, self.failed.text())) here.tell("{s}", .{text});
    self.failed.set(text);
}
