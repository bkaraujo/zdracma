//! Use case of the settings: orchestrates the business rule of `domain/settings.zig` and the store.
const domain = @import("domain/preferences/settings.zig");
const facades = @import("application/facade/settings_facade.zig");
const stores = @import("application/ports/settings_store.zig");

pub const SettingsUseCase = struct {
    settings: domain.Settings = .{},
    store: stores.SettingsStore,

    pub fn get(self: *const SettingsUseCase, name: []const u8) facades.Outcome {
        return domain.get(&self.settings, name);
    }

    /// Only what the rule accepts is kept.
    pub fn set(self: *SettingsUseCase, name: []const u8, value: []const u8) !facades.Outcome {
        const outcome = domain.set(&self.settings, name, value);
        switch (outcome) {
            .done => try self.store.save(&self.settings),
            .refused => {},
        }
        return outcome;
    }
};
