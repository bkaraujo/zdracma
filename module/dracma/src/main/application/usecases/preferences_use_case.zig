//! Use cases of the preferences context (settings of the device): orchestrates the business rule of `domain/settings.zig` and the store.
const stores = @import("application/ports/settings_store.zig");
const domain = @import("domain/preferences/settings.zig");
const refusals = @import("domain/shared/refusal.zig");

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
