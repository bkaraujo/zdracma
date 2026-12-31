//! The preferences of the user of the session, kept with its account: read once it signs in, they take the place of the
//! ones of this device; what it changes from then on is sent. The device keeps them too (`Preferences`), for before
//! Entrar and for when they cannot be read.
const std = @import("std");
const Allocator = std.mem.Allocator;

const AccountFacade = @import("application/ports/account_settings.zig").AccountFacade;
const domain = @import("domain/preferences/settings.zig");
const Refusal = @import("domain/shared.zig").refusal.Refusal;
const gates = @import("infrastructure/ui/screens/access/gate.zig");
const Preferences = @import("infrastructure/ui/screens/form/preferences.zig").Preferences;
const Ask = @import("infrastructure/ui/shell/runner.zig").Ask;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.ui.shell";

const Nothing = struct {};
const Kept = struct { refused: ?Refusal };

fn load(facade: AccountFacade, scratch: Allocator, _: Nothing) anyerror![]const domain.Named {
    return facade.load(scratch);
}

fn keep(facade: AccountFacade, _: Allocator, changed: []const domain.Named) Kept {
    return .{ .refused = facade.keep(changed) };
}

/// What is asked of the account of the session, one reading and one change at a time.
pub const Account = struct {
    loading: Ask(AccountFacade, Nothing, anyerror![]const domain.Named, load),
    keeping: Ask(AccountFacade, []const domain.Named, Kept, keep),
    /// The preferences of this session were asked for.
    asked: bool = false,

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
        if (!gate.signed()) return self.leave(preferences);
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
};
