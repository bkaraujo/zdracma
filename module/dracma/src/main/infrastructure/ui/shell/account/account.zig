//! The functions of `shell/account`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const AccountFacade = @import("application/preferences.zig").AccountFacade;
const domain = @import("domain/preferences.zig");
const Preferences = @import("infrastructure/ui/screens.zig").preferences.Preferences;
const gates = @import("infrastructure/ui/screens.zig").gate;
const types = @import("infrastructure/ui/shell/account/types.zig");
const Account = types.Account;
const Kept = types.Kept;
const Nothing = types.Nothing;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.ui.shell.account";

pub fn load(facade: AccountFacade, scratch: Allocator, _: Nothing) anyerror![]const domain.Named {
    return facade.load(scratch);
}

pub fn keep(facade: AccountFacade, _: Allocator, changed: []const domain.Named) Kept {
    return .{ .refused = facade.keep(changed) };
}

pub fn init(gpa: Allocator) Account {
    return .{ .loading = .init(gpa), .keeping = .init(gpa) };
}

pub fn deinit(self: *Account) void {
    self.loading.deinit();
    self.keeping.deinit();
}

/// Once a pass: asks what the session needs and acts on what landed. `scheme` is the one in use. What was not kept
/// goes on in use here, and a notice says why.
pub fn follow(self: *Account, gate: *gates.Gate, preferences: *Preferences, scheme: *domain.Scheme, here: gates.Here) !void {
    if (!gate.signed()) return leave(self, preferences);
    if (!self.asked) {
        self.asked = true;
        try self.loading.ask(gate.reads orelse gate.runner, (gate.reader orelse gate.facade).settings, .{});
    }

    const logger = @import("commons/logger.zig");
    if (self.loading.take()) |answer| {
        if (answer.result) |found| {
            if (try preferences.take(found)) |kept| scheme.* = kept;
        } else |err| logger.warn(module_name, "preferences of the account not read: {t}", .{err});
    }
    if (!self.keeping.waiting) {
        const changed = try preferences.changes(here.scratch, scheme.*);
        if (changed.len > 0) try self.keeping.ask(gate.runner, gate.facade.settings, changed);
    }
    const answer = self.keeping.take() orelse return;
    const why = answer.result.refused orelse return;
    if (std.mem.eql(u8, why.key, gates.expired_key)) {
        gate.lists.expired = true;
        return;
    }
    here.toasts.push(try here.said(why), here.now);
}

/// No session: nothing of who left goes to who signs in next.
fn leave(self: *Account, preferences: *Preferences) void {
    self.asked = false;
    self.loading.drop();
    self.keeping.drop();
    preferences.chosen = .{};
    preferences.unsent = .{};
}
