//! Use cases of the preferences context: orchestrates the business rule of `domain/preferences/settings.zig` and the store,
//! of the device (`PreferencesUseCase`) or of the account of the user (`AccountPreferencesUseCase`).
const Allocator = @import("std").mem.Allocator;

const accounts = @import("application/ports/account_settings.zig");
const stores = @import("application/ports/settings_store.zig");
const domain = @import("domain/preferences/settings.zig");
const refusals = @import("domain/shared.zig").refusal;

/// The settings in use, and the store that keeps them at each change accepted.
pub const PreferencesUseCase = struct {
    settings: domain.Settings = .{},
    store: stores.SettingsStore,

    pub fn get(self: *const PreferencesUseCase, name: []const u8) refusals.Outcome(u8) {
        return domain.get(&self.settings, name);
    }

    /// Only what the rule accepts is kept.
    pub fn set(self: *PreferencesUseCase, name: []const u8, value: []const u8) !refusals.Outcome(u8) {
        const outcome = domain.set(&self.settings, name, value);
        switch (outcome) {
            .done => try self.store.save(&self.settings),
            .refused => {},
        }
        return outcome;
    }
};

/// The preferences kept with the account of the user of the session.
pub const AccountPreferencesUseCase = struct {
    store: accounts.AccountStore,

    /// Those the user set; one the rule does not take (any more) is left out.
    pub fn load(self: AccountPreferencesUseCase, scratch: Allocator) ![]const domain.Named {
        const found = try self.store.load(scratch);
        const taken = try scratch.alloc(domain.Named, found.len);
        var count: usize = 0;
        for (found) |one| switch (try domain.checked(scratch, one)) {
            .done => |good| {
                taken[count] = good;
                count += 1;
            },
            .refused => {},
        };
        return taken[0..count];
    }

    /// Keeps all of `typed`, and gives them as kept; or none, and says the first one refused.
    pub fn keep(self: AccountPreferencesUseCase, scratch: Allocator, typed: []const domain.Named) !refusals.Outcome([]const domain.Named) {
        const taken = try scratch.alloc(domain.Named, typed.len);
        for (taken, typed) |*slot, one| switch (try domain.checked(scratch, one)) {
            .done => |good| slot.* = good,
            .refused => |refused| return .{ .refused = refused },
        };
        try self.store.keep(taken);
        return .{ .done = taken };
    }
};
